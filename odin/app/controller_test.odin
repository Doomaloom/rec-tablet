package app

import "../contracts"
import "../platform/sdl"
import "../shared/components/textinput"
import "../shared/ui/layout"
import "internal/geometry"
import "core:testing"
import api "vendor:sdl2"

Fixture :: struct {
	s: contracts.State,
	changed: contracts.Callback,
	data: rawptr,
	holds, taps, leaves, closes, setup, backs, fullscreen, events, page: int,
}

snapshot :: proc(o: rawptr) -> contracts.State { return (^Fixture)(o).s }
subscribe :: proc(o: rawptr, fn: contracts.Callback, data: rawptr) {
	f := (^Fixture)(o)
	f.changed,f.data = fn,data
}
back :: proc(o: rawptr) -> string { (^Fixture)(o).backs += 1; return "" }
setup :: proc(o: rawptr) -> string { (^Fixture)(o).setup += 1; return "" }
page :: proc(o: rawptr, d: int) -> string { (^Fixture)(o).page += d; return "" }
hold :: proc(o: rawptr) { (^Fixture)(o).holds += 1 }
choose :: proc(o: rawptr, id: string) -> string { (^Fixture)(o).taps += 1; return "" }
fullscreen :: proc(o: rawptr) { (^Fixture)(o).fullscreen += 1 }
leave :: proc(o: rawptr) { (^Fixture)(o).leaves += 1 }
deactivate :: proc(o: rawptr) { (^Fixture)(o).closes += 1 }
overlay :: proc(o: rawptr, surface: layout.Surface) {}
input :: proc(o: rawptr, e: sdl.Event, now: u64) -> bool {
	(^Fixture)(o).events += 1
	return true
}

attach :: proc(v: ^View, f: ^Fixture) {
	f.s.owner = f
	f.s.on_leave = leave
	mount(v,{owner=f,snapshot=snapshot,subscribe=subscribe,back=back,open_setup=setup,page=page,deactivate=deactivate},
	      10,{select_row=choose,window=f,fullscreen=fullscreen})
}

tap :: proc(v: ^View, x,y: f32, now: u64) {
	handle(v,{kind=.Down,x=x,y=y},now)
	handle(v,{kind=.Up,x=x,y=y},now+1)
}

@(test)
layout_and_touch :: proc(t: ^testing.T) {
	v: View
	f: Fixture
	rows := [2]contracts.Row{{id="one",label="First",on_hold=hold,hold_ms=500},{id="two",disabled=true}}
	f.s = {screen="classes",page_count=3,rows=rows[:],columns=2,footer_action="Save",can_back=true}
	attach(&v,&f)
	testing.expect(t,contracts.body_rect(&f.s) == layout.Rect{60,52,880,492})
	bar,thumb := geometry.track(&f.s)
	testing.expect(t,bar == layout.Rect{948,52,12,492} && thumb.h == 164)
	tap(&v,120,120,20)
	tap(&v,700,120,150)
	testing.expect(t,f.taps == 0)
	tap(&v,120,120,160)
	testing.expect(t,f.taps == 1)
	handle(&v,{kind=.Down,x=120,y=120},170)
	handle(&v,{kind=.Move,x=700,y=120},180)
	handle(&v,{kind=.Up,x=120,y=120},190)
	testing.expect(t,f.taps == 1)
	handle(&v,{kind=.Down,x=120,y=120},200)
	v.dirty = false
	testing.expect(t,wait_time(&v,300) == 400)
	tick(&v,700)
	handle(&v,{kind=.Up,x=120,y=120},710)
	testing.expect(t,f.holds == 1 && f.taps == 1)
	tap(&v,990,120,720)
	testing.expect(t,f.page == 0)
	tap(&v,990,420,730)
	testing.expect(t,f.page == 1)
	f.s.screen = "dates"
	f.changed(f.data)
	testing.expect(t,!ready(&v,750) && f.leaves == 1)
	close(&v)
	close(&v)
	testing.expect(t,f.leaves == 2 && f.closes == 1 && f.changed == nil)
}

@(test)
modal_edit_and_shortcuts :: proc(t: ^testing.T) {
	v: View
	f: Fixture
	i := textinput.Input{focused=true}
	f.s = {screen="settings",input=&i,can_back=true}
	attach(&v,&f)
	defer close(&v)
	handle(&v,{kind=.Text,bytes={0='A',1='b'}},200)
	handle(&v,{kind=.Edit,key=.Backspace},210)
	testing.expect(t,textinput.value(&i) == "A")
	w: sdl.Window
	event: api.Event
	event.type = .KEYDOWN
	e: sdl.Event
	event.key.keysym.sym,event.key.keysym.mod = .M,{.LCTRL,.RSHIFT}
	testing.expect(t,sdl.translate(&w,&event,&e) && e.kind == .Setup)
	handle(&v,e,220)
	event.key.keysym.sym,event.key.keysym.mod = .LEFT,{.LALT}
	testing.expect(t,sdl.translate(&w,&event,&e) && e.kind == .Back)
	handle(&v,e,230)
	event.key.keysym.sym,event.key.keysym.mod = .F11,{}
	testing.expect(t,sdl.translate(&w,&event,&e) && e.kind == .Fullscreen)
	handle(&v,e,240)
	testing.expect(t,f.backs == 1 && f.setup == 1 && f.fullscreen == 1)
	f.s.compose_overlay,f.s.handle_body = overlay,input
	f.changed(f.data)
	tap(&v,20,20,250)
	handle(&v,{kind=.Back},260)
	testing.expect(t,f.events == 3 && f.backs == 1)
}

@(test)
wrapped_info_and_grid :: proc(t: ^testing.T) {
	v: View
	f: Fixture
	rows := [1]contracts.Row{{id="one",label="First"}}
	f.s={primary_info="Splash 1 · 16:00",rows=rows[:],page_size=6}
	short:=contracts.info_height(&f.s)
	testing.expect(t,short>=30 && short<32)
	f.s.primary_info="Splash 1 · 16:00 · Alexandria Montgomery-Sutherland · Front crawl and deep water skills"
	f.s.progress="2/3 successful attempts"
	attach(&v,&f)
	defer close(&v)
	b:=contracts.body_rect(&f.s)
	testing.expect(t,b.y>56+short && b.y+b.h==596)
	found:=false
	for item in v.plan.items[:v.plan.count] {
		if item.kind==.Row { found=item.style.max_lines == -1 && item.box.y==b.y }
	}
	testing.expect(t,found)
	f.s.primary_info="Line one\nLine two\nLine three"
	f.s.progress_in_body=true
	testing.expect(t,contracts.info_height(&f.s)>70)
}
