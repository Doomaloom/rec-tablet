package queue

import "core:fmt"
import "core:sync"
import "core:testing"

Probe :: struct {
	gate: sync.Mutex,
	last: rawptr,
	n, calls, failures, ui: int,
	bad_worker, bad_ui: bool,
}

record :: proc(payload: []byte) -> string {
	p := (^Probe)(context.user_ptr)
	sync.mutex_guard(&p.gate)
	ptr := new(int)
	if sync.current_thread_id() == p.ui || (p.last != nil && p.last != ptr) || ptr^ != 0 {
		p.bad_worker = true
	}
	ptr^ = 1
	p.last = ptr
	if payload[0] != u8(p.n) { p.bad_worker = true }
	p.n += 1
	if payload[1] != 0 { return fmt.tprintf("failure %d", p.n) }
	return ""
}

receive :: proc(owner: rawptr, err: string) {
	p := (^Probe)(owner)
	if sync.current_thread_id() != p.ui { p.bad_ui = true }
	p.calls += 1
	switch err {
	case "":
	case "failure 2": p.failures += 1
	case: p.bad_ui = true
	}
}

@(test)
fifo_and_shutdown :: proc(t: ^testing.T) {
	q: Queue
	p := Probe{ui = sync.current_thread_id()}
	if !testing.expect(t, start(&q, &p, receive, &p)) { return }
	large: [Payload_Size+1]byte
	testing.expect(t, !submit(&q, record, large[:]))
	for batch in 0..<4 {
		sync.mutex_lock(&p.gate)
		data: [2]byte
		for i in 0..<Capacity {
			data[0] = u8(batch*Capacity+i)
			testing.expect(t, submit(&q, record, data[:]))
		}
		testing.expect(t, !submit(&q, record, data[:]) && pending(&q) == Capacity)
		testing.expect(t, pump(&q) == 0)
		sync.mutex_unlock(&p.gate)
		if batch == 3 { stop(&q) } else { drain(&q) }
		testing.expect(t, pending(&q) == 0 && p.n == (batch+1)*Capacity && p.calls == p.n)
	}
	stop(&q)
	testing.expect(t, !p.bad_worker && !p.bad_ui && !submit(&q, record, nil))
}

@(test)
failed_batch_recovers :: proc(t: ^testing.T) {
	q: Queue
	p := Probe{ui = sync.current_thread_id()}
	if !testing.expect(t, start(&q, &p, receive, &p)) { return }
	defer stop(&q)
	for i in 0..<8 {
		testing.expect(t, submit(&q, record, []byte{u8(i), u8(i == 1)}))
	}
	drain(&q)
	testing.expect(t, p.n == 8 && p.calls == 8 && p.failures == 1)
	testing.expect(t, submit(&q, record, []byte{8, 0}))
	drain(&q)
	testing.expect(t, p.n == 9 && p.calls == 9 && p.failures == 1 && !p.bad_worker && !p.bad_ui)
}
