package sdl

import api "vendor:sdl2"
import "core:fmt"

Window :: struct {
	handle: ^api.Window,
	ctx: api.GLContext,
	width, height: i32,
	points_w, points_h: i32,
	active: enum { None, Touch, Mouse },
	device: api.TouchID,
	finger: api.FingerID,
}

Event :: struct {
	kind: enum { None, Quit, Down, Move, Up, Redraw, Back, Text, Enter, Edit, Setup, Fullscreen },
	bytes: [32]u8,
	key: enum { Left, Right, Home, End, Backspace, Delete },
	x, y: f32,
	timestamp_ms: u64, // SDL clock at contact, independent of dispatch delay
}

resize :: proc(w: ^Window) {
	api.GetWindowSize(w.handle, &w.points_w, &w.points_h)
	api.GL_GetDrawableSize(w.handle, &w.width, &w.height)
}

// Own the SDL video subsystem and current GL context on the calling thread.
open :: proc(w: ^Window, fullscreen: bool) -> (err: string) {
	if api.Init({.VIDEO}) != 0 {
		fmt.eprintln(api.GetError())
		return "SDL video init failed"
	}
	defer if err != "" {
		fmt.eprintln(api.GetError())
		close(w)
	}
	// Cocoa provides desktop OpenGL. The legacy 2.1 context supports GL_ALPHA
	// textures and the default vertex array used by the shared renderer.
	profile :: 0 when ODIN_OS == .Darwin else i32(api.GLprofile.ES)
	minor :: 1 when ODIN_OS == .Darwin else 0
	if api.GL_SetAttribute(.CONTEXT_PROFILE_MASK, profile) != 0 ||
	   api.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 2) != 0 ||
	   api.GL_SetAttribute(.CONTEXT_MINOR_VERSION, minor) != 0 ||
	   api.GL_SetAttribute(.DOUBLEBUFFER, 1) != 0 {
		return "SDL GL configuration failed"
	}
	flags := api.WINDOW_OPENGL
	if fullscreen { flags += api.WINDOW_FULLSCREEN_DESKTOP }
	w.handle = api.CreateWindow("Rec Tablet", 0, 0, 1024, 600, flags)
	if w.handle == nil { return "SDL window creation failed" }
	w.ctx = api.GL_CreateContext(w.handle)
	if w.ctx == nil { return "SDL GL context creation failed" }
	if api.GL_SetSwapInterval(1) != 0 { fmt.eprintln("VSync unavailable", api.GetError()) }
	resize(w)
	if w.width <= 0 || w.height <= 0 { return "SDL drawable unavailable" }
	return ""
}

close :: proc(w: ^Window) {
	if w.ctx != nil { api.GL_DeleteContext(w.ctx) }
	if w.handle != nil { api.DestroyWindow(w.handle) }
	api.QuitSubSystem({.VIDEO})
	w^ = {}
}

swap :: proc(w: ^Window) { api.GL_SwapWindow(w.handle) }

// SDL2 stamps pointer events with the low 32 bits of the monotonic clock.
// Subtract modulo 2^32 before widening. Reject future or pre-boot stamps.
event_time :: proc(stamp: u32,now: u64) -> u64 {
	age := u64(u32(now)-stamp)
	if age > now || age > 0x7fff_ffff { return now }
	return now-age
}

// Capture one contact through release. SDL also synthesizes mouse input for touch.
translate :: proc(w: ^Window, e: ^api.Event, out: ^Event) -> bool {
	out^ = {}
	#partial switch e.type {
	case .QUIT:
		out.kind = .Quit
	case .KEYDOWN:
		#partial switch e.key.keysym.sym {
		case .ESCAPE, .AC_BACK:
			if e.key.repeat == 0 { out.kind = .Back }
		case .RETURN, .KP_ENTER:
			if e.key.repeat == 0 { out.kind = .Enter }
		case .LEFT:
			if e.key.keysym.mod & api.KMOD_ALT != {} {
				if e.key.repeat == 0 { out.kind = .Back }
			} else { out.kind, out.key = .Edit, .Left }
		case .F11:
			if e.key.repeat == 0 { out.kind = .Fullscreen }
		case .M:
			mod := e.key.keysym.mod
			if e.key.repeat == 0 && mod & api.KMOD_CTRL != {} && mod & api.KMOD_SHIFT != {} {
				out.kind = .Setup
			}
		case .RIGHT: out.kind, out.key = .Edit, .Right
		case .HOME: out.kind, out.key = .Edit, .Home
		case .END: out.kind, out.key = .Edit, .End
		case .DELETE: out.kind, out.key = .Edit, .Delete
		case .BACKSPACE: out.kind, out.key = .Edit, .Backspace
		}
	case .TEXTINPUT:
		out.kind, out.bytes = .Text, e.text.text
	case .WINDOWEVENT:
		#partial switch e.window.event {
		case .CLOSE: out.kind = .Quit
		case .FOCUS_LOST:
			if w.active != .None {
				w.active = .None
				out^ = {kind=.Up, x=-1, y=-1}
			}
		case .SIZE_CHANGED, .EXPOSED, .RESTORED, .SHOWN:
			resize(w)
			out.kind = .Redraw
		}
	case .FINGERDOWN, .FINGERUP, .FINGERMOTION:
		f := e.tfinger
		if e.type == .FINGERDOWN {
			if w.active != .None { return false }
			w.active, w.device, w.finger = .Touch, f.touchId, f.fingerId
			out.kind = .Down
		} else {
			if w.active != .Touch || w.device != f.touchId || w.finger != f.fingerId { return false }
			out.kind = .Move
			if e.type == .FINGERUP { out.kind, w.active = .Up, .None }
		}
		out.timestamp_ms = event_time(f.timestamp,ticks())
		out.x, out.y = f.x*1024, f.y*600
	case .MOUSEBUTTONDOWN, .MOUSEBUTTONUP, .MOUSEMOTION:
		x, y := e.button.x, e.button.y
		if e.type == .MOUSEMOTION {
			if w.active != .Mouse || e.motion.which == api.TOUCH_MOUSEID { return false }
			x, y = e.motion.x, e.motion.y
			out.kind = .Move
		} else {
			out.timestamp_ms = event_time(e.button.timestamp,ticks())
			if e.button.which == api.TOUCH_MOUSEID || e.button.button != api.BUTTON_LEFT { return false }
			if e.type == .MOUSEBUTTONDOWN && w.active == .None {
				out.kind, w.active = .Down, .Mouse
			} else if e.type == .MOUSEBUTTONUP && w.active == .Mouse {
				out.kind, w.active = .Up, .None
			}
		}
		out.x = f32(x)*1024/f32(max(w.points_w,1))
		out.y = f32(y)*600/f32(max(w.points_h,1))
	}
	return out.kind != .None
}

poll :: proc(w: ^Window, out: ^Event) -> bool {
	e: api.Event
	for api.PollEvent(&e) {
		if translate(w, &e, out) { return true }
	}
	return false
}

wait :: proc(w: ^Window, out: ^Event, timeout_ms: i32) -> bool {
	e: api.Event
	if !api.WaitEventTimeout(&e, timeout_ms) { return false }
	return translate(w, &e, out) || poll(w, out)
}

ticks :: api.GetTicks64
start_text :: api.StartTextInput
stop_text :: api.StopTextInput

input :: proc(e: ^Event) -> string {
	for ch, i in e.bytes {
		if ch == 0 { return string(e.bytes[:i]) }
	}
	return string(e.bytes[:])
}

toggle_fullscreen :: proc(owner: rawptr) {
	w := (^Window)(owner)
	flags := api.WINDOW_FULLSCREEN_DESKTOP
	if api.GetWindowFlags(w.handle) & api.WINDOW_FULLSCREEN != {} { flags = {} }
	if api.SetWindowFullscreen(w.handle, flags) == 0 { resize(w) }
}
