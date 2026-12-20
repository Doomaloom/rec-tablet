package sdl

import "core:testing"
import api "vendor:sdl2"

@(test)
single_pointer :: proc(t: ^testing.T) {
	w := Window{points_w = 512, points_h = 300}
	e: api.Event
	out: Event
	e.tfinger = {type = .FINGERDOWN, x = 0.25, y = 0.75}
	testing.expect(t, translate(&w, &e, &out) && out == Event{kind=.Down, x=256, y=450})
	e.tfinger.fingerId = 1
	testing.expect(t, !translate(&w, &e, &out))
	e.tfinger.type = .FINGERUP
	testing.expect(t, !translate(&w, &e, &out))
	e.tfinger.fingerId = 0
	testing.expect(t, translate(&w, &e, &out) && out.kind == .Up)
	e.button = {type = .MOUSEBUTTONDOWN, which = api.TOUCH_MOUSEID, button = 1}
	testing.expect(t, !translate(&w, &e, &out))
	e.button = {type = .MOUSEBUTTONDOWN, x = 100, y = 75, button = 1}
	testing.expect(t, translate(&w, &e, &out) && out == Event{kind=.Down, x=200, y=150})
}

@(test)
command_repeat :: proc(t: ^testing.T) {
	w: Window
	e: api.Event
	out: Event
	for key in ([4]api.Keycode{.ESCAPE, .AC_BACK, .RETURN, .KP_ENTER}) {
		e.key = {type=.KEYDOWN, keysym={sym=key}}
		testing.expect(t, translate(&w,&e,&out))
		e.key.repeat = 1
		testing.expect(t, !translate(&w,&e,&out))
	}
	e.key.keysym.sym = .BACKSPACE
	testing.expect(t, translate(&w,&e,&out) && out.kind == .Edit)
}

@(test)
event_time_wrap :: proc(t: ^testing.T) {
	epoch :: 1<<32
	testing.expect(t,event_time(1,epoch+3)==epoch+1)
	testing.expect(t,event_time(0xffff_fffe,epoch+3)==epoch-2)
	testing.expect(t,event_time(0,epoch+3)==epoch)
	testing.expect(t,event_time(4,epoch+3)==epoch+3)
	testing.expect(t,event_time(0xffff_fffe,3)==3)
	testing.expect(t,event_time(50,5000)==50)
}
