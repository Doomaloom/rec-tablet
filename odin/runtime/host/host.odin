// SDL, the mounted workflow and all presenter callbacks belong to the UI thread.
package host

import "core:strings"
import "../../app"
import "../../curriculum"
import "../../features/login"
import nav "../../navigation"
import "../../platform/fonts"
import "../../platform/gles"
import "../../platform/memory"
import "../../platform/queue"
import "../../platform/sdl"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import "../../workflow"
import "../session"

Options :: struct {
	database,share_server,screenshot: string,
	fullscreen,smoke_test: bool,
}

Host :: struct {
	device: session.Session,
	form: login.Component,
	request: u64,
	dirty,logout_requested: bool,
	w: workflow.Workflow,
	view: app.View,
	window: sdl.Window,
	mem: memory.Lifetimes,
}

changed :: proc(o: rawptr) { (^Host)(o).dirty = true }
server :: proc(o: rawptr) -> string { return session.server(&(^Host)(o).device) }
save_server :: proc(o: rawptr,value: string) -> string { return session.save_server(&(^Host)(o).device,value) }
cancel :: proc(o: rawptr) { session.cancel_login(&(^Host)(o).device) }
request :: proc(o: rawptr,code: [6]byte,id: u64) {
	h := (^Host)(o)
	h.request = id
	code := code
	if err := session.login(&h.device,string(code[:])); err!="" { login.complete(&h.form,id,err) }
}

mount_login :: proc(h: ^Host) {
	h.form = {options={data=h,login=request,cancel=cancel,server=server,save_server=save_server}}
	login.subscribe(&h.form,changed,h)
	login.inform(&h.form,h.device.notice)
}

mount_workflow :: proc(h: ^Host,now: u64) -> string {
	context.allocator = h.mem.screen
	s := &h.device
	err := workflow.init(&h.w,s.store,s.date,{
		owner=h,logout=request_logout,server=server,save_server=save_server,sync_notice=s.notice,async_saves=true,
	})
	if err!="" { return err }
	login.deactivate(&h.form)
	app.mount(&h.view,nav.presenter(&h.w.n),now,{
		select_row=nav.choose,subscribe_edits=nav.listen_edits,fullscreen=sdl.toggle_fullscreen,window=&h.window,
	})
	return ""
}

request_logout :: proc(o: rawptr) {
	h := (^Host)(o)
	// A failed save cancels the queued action, leaving the workflow available for retry.
	nav.run(&h.w.n,proc(data: rawptr)->string { (^Host)(data).logout_requested = true; return "" },h)
}

unmount :: proc(h: ^Host) {
	if !h.w.active { return }
	app.close(&h.view)
	workflow.destroy(&h.w)
	free_all(h.mem.screen)
}

tick :: proc(h: ^Host,now: u64) -> string {
	if h.w.active {
		app.tick(&h.view,now)
		nav.pump(&h.w.n)
		if h.logout_requested {
			h.logout_requested = false
			nav.drain_saves(&h.w.n)
			if err := session.logout(&h.device); err!="" { nav.fail(&h.w.n,err); return "" }
			unmount(h)
			mount_login(h)
		}
	} else { login.tick(&h.form,now) }
	s := &h.device
	switch session.poll(s) {
	case .Login:
		login.complete(&h.form,h.request,s.err)
		if s.err=="" { return mount_workflow(h,now) }
	case .Logout:
		// The instructor may already be entering the next code.
		if s.err!="" { login.fail(&h.form,s.err) } else { login.inform(&h.form,s.notice) }
	case .None:
	}
	return ""
}

wait_time :: proc(h: ^Host,now: u64) -> i32 {
	timeout: i32 = -1
	pending := session.busy(&h.device)
	if h.w.active {
		timeout = app.wait_time(&h.view,now)
		pending = pending || queue.pending(&h.w.n.writes)>0
	} else if h.dirty { return 0 }
	else if h.form.pressed==.Clear {
		timeout = i32(max(0,i64(h.form.down_ms+login.Hold_MS)-i64(now)))
	}
	if pending && (timeout<0 || timeout>16) { return 16 }
	return timeout
}

handle :: proc(h: ^Host,e: sdl.Event,now: u64) {
	if h.w.active {
		if !h.logout_requested { app.handle(&h.view,e,now) }
		return
	}
	#partial switch e.kind {
	case .Redraw: h.dirty = true
	case .Fullscreen: sdl.toggle_fullscreen(&h.window); h.dirty = true
	case .Setup: login.open_setup(&h.form)
	case: login.handle(&h.form,e,now)
	}
}

draw :: proc(h: ^Host,s: layout.Surface,path := "") -> string {
	w := &h.window
	gles.begin(s.r,w.width,w.height,theme.Background)
	if h.w.active { app.draw(&h.view,s) } else { login.draw(&h.form,s) }
	if e := gles.end(s.r); e!="" { return e }
	if path!="" {
		if e := screenshot(w,path); e!="" { return e }
	}
	sdl.swap(w)
	h.dirty = false
	return ""
}

loop :: proc(h: ^Host,s: layout.Surface,options: Options) -> string {
	context.allocator,context.temp_allocator = h.mem.frame,h.mem.frame
	mount_login(h)
	defer login.deactivate(&h.form)
	defer unmount(h)
	if err := draw(h,s,options.screenshot); err!="" || options.smoke_test { return err }
	sdl.start_text()
	defer sdl.stop_text()
	for {
		memory.reset_frame(&h.mem)
		e: sdl.Event
		if sdl.wait(&h.window,&e,wait_time(h,sdl.ticks())) {
			for {
				if e.kind==.Quit { return "" }
				handle(h,e,sdl.ticks())
				if !sdl.poll(&h.window,&e) { break }
			}
		}
		if err := tick(h,sdl.ticks()); err!="" { return err }
		if h.dirty || h.view.dirty {
			if err := draw(h,s); err!="" { return err }
		}
	}
}

run :: proc(options: Options) -> (err: string) {
	h := new(Host)
	defer free(h)
	if !memory.init(&h.mem) { return "Cannot allocate application memory" }
	defer memory.destroy(&h.mem)
	b: curriculum.Bundle
	if !curriculum.init(&b,h.mem.session) { return "Curriculum unavailable" }
	if err = session.init(&h.device,options.database,options.share_server,&b); err!="" { return err }
	defer {
		close_err := session.close(&h.device)
		if err=="" { err = close_err }
	}
	if err = sdl.open(&h.window,options.fullscreen); err!="" { return err }
	defer sdl.close(&h.window)
	r := new(gles.Renderer,h.mem.session)
	if err = gles.init(r); err!="" { return err }
	defer gles.destroy(r)
	f := new(fonts.Cache,h.mem.session)
	if err = fonts.init(f,r); err!="" { return err }
	defer fonts.destroy(f)
	if problem := loop(h,{r,f},options); problem!="" { return strings.clone(problem,context.temp_allocator) }
	return ""
}
