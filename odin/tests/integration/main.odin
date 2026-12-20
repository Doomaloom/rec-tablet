// Run from the repository root with SDL_VIDEODRIVER=offscreen.
package main

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "../../platform/sdl"
import "../../platform/gles"
import "../../platform/fonts"
import "../../shared/ui/theme"
import "../../app"
import nav "../../navigation"
import "../../curriculum"
import "../../workflow"
import "../../repository/store"
import "../../repository/classes"
import "../../repository/attendance"
import "../../repository/assessment"
import tr "../../repository/transfer"
import wire "../../transfer"

Step :: struct {
	PNG,Screen,Title: string,
	Tap: []int,
	Rows:int,
}

Harness :: struct {
	window:sdl.Window,
	renderer:gles.Renderer,
	cache:fonts.Cache,
	bundle:curriculum.Bundle,
	steps:[]Step,
	w:workflow.Workflow,
	v:app.View,
}

check :: proc(e:string) {
	if e!="" { fmt.eprintln(e); os.exit(2) }
}

require :: proc(ok:bool,reason:string) {
	if !ok { check(reason) }
}

tap :: proc(v:^app.View,point:[2]f32,now:u64) {
	app.handle(v,{kind=.Down,x=point[0],y=point[1]},now)
	app.handle(v,{kind=.Up,x=point[0],y=point[1]},now+50)
}

draw :: proc(h:^Harness) {
	r := &h.renderer
	gles.begin(r,1024,600,theme.Background)
	app.draw(&h.v,{r,&h.cache})
	check(gles.end(r))
}

capture :: proc(step:Step,folder := "dist/replay") {
	header :: "P6\n1024 600\n255\n"
	rgba := make([]byte,1024*600*4)
	gles.glReadPixels(0,0,1024,600,0x1908,0x1401,raw_data(rgba))
	out := make([]byte,len(header)+1024*600*3)
	copy(out,transmute([]byte)string(header))
	for y in 0..<600 {
		for x in 0..<1024 {
			i := len(header)+(y*1024+x)*3
			j := ((599-y)*1024+x)*4
			copy(out[i:i+3],rgba[j:j+3])
		}
	}
	file := fmt.aprintf("%s/%s.ppm",folder,os.stem(step.PNG))
	require(os.write_entire_file(file,out)==nil,"Cannot write replay")
}

// A fresh database and arena for every mount. The renderer and atlas survive
// teardown, as on a device where the next instructor signs in.
run :: proc(h:^Harness,path:string,images,bench,verbose:bool,timed := false) {
	arena:virtual.Arena
	require(virtual.arena_init_growing(&arena)==nil,"Replay arena")
	defer virtual.arena_destroy(&arena)
	context.allocator=virtual.arena_allocator(&arena)
	context.temp_allocator=context.allocator
	db,e := store.open(path,&h.bundle)
	check(e)
	defer store.close(&db)
	p,decode_err := wire.decode_package(#load("../../../examples/classes.json"))
	check(decode_err)
	if timed { timed_roster(&p.courses[0]) }
	if bench {
		people := make([]wire.SwimmerInput,12)
		for &person,i in people {
			person.source_id=fmt.aprintf("bench-%02d",i)
			person.name=fmt.aprintf("Student%02d",i)
		}
		p.courses[0].swimmers=people
	}
	_,import_err := tr.import_package(&db,p)
	check(import_err)
	date :: "2026-09-04"
	courses,course_err := classes.list_courses(&db,date)
	check(course_err)
	course := courses[0]
	people,roster_err := classes.list_roster(&db,course.id)
	check(roster_err)
	for person,i in people {
		check(attendance.set_attendance(&db,person.id,course.lesson_id,"present" if timed || (bench && i>0) else "absent"))
	}
	w,v := &h.w,&h.v
	check(workflow.init(w,&db,date,{async_saves=true}))
	defer workflow.destroy(w)
	app.mount(v,nav.presenter(&w.n),0,{select_row=nav.choose,subscribe_edits=nav.listen_edits})
	defer app.close(v)
	if timed { timed_capture(h,images); return }
	persistent := context.allocator
	frame:virtual.Arena
	require(virtual.arena_init_growing(&frame)==nil,"Frame arena")
	defer virtual.arena_destroy(&frame)
	person,skill,criterion,attempt:string
	for step,i in h.steps {
		context.allocator=virtual.arena_allocator(&frame)
		context.temp_allocator=context.allocator
		defer virtual.arena_free_all(&frame)
		if step.Tap!=nil { tap(v,[2]f32{f32(step.Tap[0]),f32(step.Tap[1])},u64(i*1000)) }
		if i==5 || i==6 || i==7 || i==11 {
			require(w.n.writes.tail>w.n.writes.head,"Edit was not submitted asynchronously")
		}
		nav.drain_saves(&w.n)
		state := v.state
		if verbose { fmt.println(i,state.screen,state.title,state.row_count,state.notice) }
		check(w.n.save_error)
		rows := 12 if bench && step.Screen=="attendance" else step.Rows
		if state.screen!=step.Screen || state.title!=step.Title || state.row_count!=rows || state.error {
			check(fmt.aprintf("%s expected %s/%s/%d got %s/%s/%d %s",step.PNG,step.Screen,step.Title,rows,state.screen,state.title,state.row_count,state.notice))
		}
		switch i {
		case 4: person=strings.clone(state.rows[0].id,persistent)
		case 5,6,7:
			status := "absent" if i==6 else "present"
			saved,err := attendance.attendance_for(&db,course.lesson_id)
			check(err)
			require(state.rows[0].status==status && saved[person]==status,"Attendance did not persist")
		case 10:
			skill=strings.clone(nav.frame(&w.n).skill,persistent)
			criterion=strings.clone(state.rows[0].id,persistent)
		case 11:
			require(state.rows[0].id==criterion && state.rows[0].status=="successful","Criterion did not toggle")
			list,err := store.list_attempts(&db,person,skill,course.curriculum_version)
			check(err)
			require(len(list)==1 && list[0].submitted_at==nil,"Expected one pending attempt")
			attempt=strings.clone(list[0].id,persistent)
			draft,problem := assessment.draft(&db,attempt)
			check(problem)
			require(draft[criterion]=="successful","Missing persisted mark")
		case 12:
			list,err := store.list_attempts(&db,person,skill,course.curriculum_version)
			check(err)
			_,problem := assessment.draft(&db,attempt)
			require(len(list)==0 && problem==store.NOT_FOUND,"Discard retained draft or attempt")
		}
		draw(h)
		if images { capture(step) }
		sdl.swap(&h.window)
		if bench && i==4 { benchmark(h,[2]f32{f32(h.steps[5].Tap[0]),f32(h.steps[5].Tap[1])}); return }
	}
}

main :: proc() {
	context.allocator=context.temp_allocator
	images,bench,timed := false,false,false
	for arg in os.args[1:] {
		switch arg {
		case "--capture": images=true
		case "--timed-capture": timed=true
		case "--benchmark": bench=true
		case: check("Usage: integration [--capture] [--benchmark] [--timed-capture]")
		}
	}
	if images {
		if err := os.make_directory_all("dist/replay"); err!=nil && err!=.Exist { check("Cannot create dist/replay") }
	}
	h := new(Harness)
	err := json.unmarshal(#load("sequence.json"),&h.steps); require(err==nil && len(h.steps)==15,"Invalid sequence")
	check(sdl.open(&h.window,false))
	defer sdl.close(&h.window)
	check(gles.init(&h.renderer))
	defer gles.destroy(&h.renderer)
	check(fonts.init(&h.cache,&h.renderer))
	defer fonts.destroy(&h.cache)
	require(curriculum.init(&h.bundle),"Cannot load curriculum")
	dir,e := os.make_directory_temp("","integration",context.allocator)
	require(e==nil,"Cannot make temporary directory")
	defer os.remove_all(dir)
	run(h,fmt.aprintf("%s/heat",dir),timed,false,false,true)
	fmt.println("Verified timed heat replay")
	if timed { return }
	for i in 0..<3 { run(h,fmt.aprintf("%s/db%d",dir,i),images && i==0,false,i==0) }
	fmt.println("Verified 15 frames across 3 workflow lifecycles")
	if bench { run(h,fmt.aprintf("%s/bench",dir),false,true,false) }
}
