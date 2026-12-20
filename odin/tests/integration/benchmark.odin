package main

import "core:fmt"
import "core:mem"
import "core:mem/virtual"
import "core:slice"
import "core:sys/posix"
import "core:time"
import "../../app"
import nav "../../navigation"
import "../../platform/queue"
import "../../platform/sdl"
import feature "../../features/attendance"
import "../../repository/attendance"

cpu_ns :: proc() -> i64 {
	ts:posix.timespec
	require(posix.clock_gettime(.THREAD_CPUTIME_ID,&ts)==nil,"Thread CPU clock unavailable")
	return i64(ts.tv_sec)*1_000_000_000+i64(ts.tv_nsec)
}

report :: proc(label:string,samples:[]i64) {
	slice.sort(samples)
	n := len(samples)
	fmt.printf("%s ns p50=%d p95=%d p99=%d\n",label,samples[n/2],samples[n*95/100],samples[n*99/100])
}

present:bool

memory_write :: proc(payload:[]byte) -> string {
	present=payload[0]==1
	return ""
}

memory_prepare :: proc(owner:rawptr,id:string) -> (nav.Edit,bool) {
	edit,ok := feature.prepare(owner,id)
	edit.save=memory_write
	return edit,ok
}

// Isolate selection and the subscribed button update. Use the actual
// attendance payload but a single in-memory status instead of SQLite.
selection :: proc(n:^nav.Controller,id:string) {
	n.async=false
	n.features[.Attendance].prepare=memory_prepare
	defer {
		n.features[.Attendance].prepare=feature.prepare
		n.async=true
	}
	context.allocator=mem.panic_allocator()
	context.temp_allocator=mem.panic_allocator()
	for _ in 0..<1000 { check(nav.select_row(n,id)) }
	for sample in 0..<3 {
		start := time.tick_now()
		for _ in 0..<100_000 { check(nav.select_row(n,id)) }
		elapsed := time.tick_since(start)
		require(!present && n.state.rows[0].status=="absent","Memory write mismatch")
		fmt.printf("Memory select sample=%d ns/op=%.2f\n",sample+1,f64(elapsed)/100_000)
	}
}

benchmark :: proc(h:^Harness,point:[2]f32) {
	n,v := &h.w.n,&h.v
	id := n.state.rows[0].id
	require(n.state.row_count==12 && n.state.rows[0].status=="absent","Invalid benchmark roster")
	screen := &n.screens[n.current]
	used := virtual.arena_total_used(screen)
	selection(n,id)
	warm :: 32
	count :: 200
	edit,submit,cpu,commit,swap:[count]i64
	peak,quads,batches,uploads,shapes := 0,0,0,0,0
	for i in -warm..<count {
		if i==0 { uploads,shapes=h.cache.uploads,h.cache.shapes }
		{
			context.allocator=mem.panic_allocator()
			context.temp_allocator=mem.panic_allocator()
			cpu_start := cpu_ns()
			start := time.tick_now()
			tap(v,point,u64(i+warm+10)*1000)
			edited := time.tick_since(start)
			draw(h)
			submitted := time.tick_since(start)
			work := cpu_ns()-cpu_start
			pending := queue.pending(&n.writes)
			require(pending==1,"Expected one async save per tap")
			peak=max(peak,pending)
			nav.drain_saves(n)
			drained := time.tick_since(start)
			sdl.swap(&h.window)
			presented := time.tick_since(start)
			require(!v.state.error && (n.state.rows[0].status=="present")==(i%2==0),"Unexpected attendance result")
			if i>=0 {
				edit[i],submit[i],cpu[i]=i64(edited),i64(submitted),work
				commit[i],swap[i]=i64(drained-submitted),i64(presented-drained)
				quads+=h.renderer.quads
				batches+=h.renderer.batches
			}
		}
	}
	require(screen==&n.screens[n.current] && virtual.arena_total_used(screen)==used,"Incremental edit grew the screen arena")
	marks,err := attendance.attendance_for(h.w.attendance.db,nav.frame(n).lesson)
	check(err)
	require(marks[id]=="absent","Last async write missing")
	fmt.printf("12 swimmers warmup=%d samples=%d queue_peak=%d/%d screen_growth=0 B UI context allocations=0\n",warm,count,peak,queue.Capacity)
	fmt.printf("Mean quads=%.1f batches=%.1f atlas_uploads=%d shapes=%d\n",f64(quads)/count,f64(batches)/count,h.cache.uploads-uploads,h.cache.shapes-shapes)
	report("Tap to edit",edit[:])
	report("Tap to GLES submission",submit[:])
	report("UI thread CPU through submission",cpu[:])
	report("Remaining wait for SQLite after submission",commit[:])
	report("SDL swap",swap[:])

	// Leave an odd burst queued through unmount. Closing must wait for the
	// last desired state before another instructor can claim the store.
	burst :: queue.Capacity-1
	lesson := nav.frame(n).lesson
	for i in 0..<burst { tap(v,point,u64(i+warm+count+10)*1000) }
	require(queue.pending(&n.writes)==burst && n.state.rows[0].status=="present","Rapid taps were dropped")
	app.close(v)
	marks,err=attendance.attendance_for(h.w.attendance.db,lesson)
	check(err)
	require(queue.pending(&n.writes)==0 && marks[id]=="present","Close lost the final write")
	fmt.printf("Unmount drained %d queued edits and persisted the last mark\n",burst)
}
