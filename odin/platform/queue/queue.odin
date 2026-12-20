package queue

import "core:mem/virtual"
import "core:sync"
import "core:thread"

Capacity :: 128
Payload_Size :: 1024

// Run borrows a pointer-free command and per-job scratch. context.user_ptr
// points to the worker's store. Complete borrows err only during the call.
Run :: proc(payload: []byte) -> string
Complete :: proc(owner: rawptr, err: string)

Slot :: struct #align(16) {
	data: [Payload_Size]byte,
	run: Run,
	size: int,
}

// One UI producer and one worker. Slots stay reserved until pump delivers
// their completions. Keep Queue and both owners alive and stationary until stop.
Queue :: struct {
	mu: sync.Mutex,
	work, finished: sync.Cond,
	worker: ^thread.Thread,
	scratch: virtual.Arena,
	worker_owner, owner: rawptr,
	complete: Complete,
	slots: [Capacity]Slot,
	head, done, tail: int,
	closing: bool,
}

start :: proc(q: ^Queue, worker_owner: rawptr, complete: Complete, owner: rawptr) -> bool {
	if q.worker != nil { return false }
	q^ = {}
	if virtual.arena_init_growing(&q.scratch, 1<<20) != nil { return false }
	q.worker = thread.create(worker_main)
	if q.worker == nil {
		virtual.arena_destroy(&q.scratch)
		return false
	}
	q.worker_owner, q.complete, q.owner = worker_owner, complete, owner
	q.worker.data = q
	thread.start(q.worker)
	return true
}

// Returns false without taking ownership when stopped, full or oversized.
submit :: proc(q: ^Queue, run: Run, payload: []byte) -> bool {
	if run == nil || len(payload) > Payload_Size { return false }
	sync.mutex_guard(&q.mu)
	if q.worker == nil || q.closing || q.tail-q.head == Capacity { return false }
	slot := &q.slots[q.tail%Capacity]
	slot.run = run
	slot.size = copy(slot.data[:], payload)
	q.tail += 1
	sync.cond_signal(&q.work)
	return true
}

pending :: proc(q: ^Queue) -> int {
	sync.mutex_guard(&q.mu)
	return q.tail-q.head
}

worker_main :: proc(t: ^thread.Thread) {
	q := (^Queue)(t.data)
	context.user_ptr = q.worker_owner
	context.allocator = virtual.arena_allocator(&q.scratch)
	context.temp_allocator = context.allocator
	sync.mutex_lock(&q.mu)
	defer sync.mutex_unlock(&q.mu)
	for {
		for q.done == q.tail && !q.closing { sync.cond_wait(&q.work, &q.mu) }
		if q.done == q.tail { return }
		slot := &q.slots[q.done%Capacity]
		sync.mutex_unlock(&q.mu)

		err := slot.run(slot.data[:slot.size])
		if len(err) > Payload_Size { err = "Save failed (error message too long)" }
		slot.size = copy(slot.data[:], transmute([]byte)err)
		virtual.arena_free_all(&q.scratch)

		sync.mutex_lock(&q.mu)
		q.done += 1
		sync.cond_signal(&q.finished)
	}
}

// Only the UI thread calls pump, drain and stop. Never hold the queue lock
// across UI code. Copying the result permits immediate reuse of the slot.
pump :: proc(q: ^Queue) -> int {
	count := 0
	for {
		sync.mutex_lock(&q.mu)
		if q.head == q.done {
			sync.mutex_unlock(&q.mu)
			return count
		}
		slot := &q.slots[q.head%Capacity]
		buf: [Payload_Size]byte
		n := copy(buf[:], slot.data[:slot.size])
		q.head += 1
		sync.mutex_unlock(&q.mu)
		if q.complete != nil { q.complete(q.owner, string(buf[:n])) }
		count += 1
	}
}

// Wait for the worker without requiring UI dispatch to free slots.
drain :: proc(q: ^Queue) {
	sync.mutex_lock(&q.mu)
	for q.done != q.tail { sync.cond_wait(&q.finished, &q.mu) }
	sync.mutex_unlock(&q.mu)
	pump(q)
}

stop :: proc(q: ^Queue) {
	sync.mutex_lock(&q.mu)
	if q.worker == nil || q.closing {
		sync.mutex_unlock(&q.mu)
		return
	}
	q.closing = true
	sync.cond_signal(&q.work)
	sync.mutex_unlock(&q.mu)
	thread.join(q.worker)
	thread.destroy(q.worker)
	q.worker = nil
	virtual.arena_destroy(&q.scratch)
	pump(q)
}
