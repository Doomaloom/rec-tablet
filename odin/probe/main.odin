package main

import "core:fmt"
import "core:os"
import "core:strings"
import sdl "vendor:sdl2"

foreign import gles "system:GLESv2"
foreign gles {
	glGetString :: proc(name: u32) -> cstring ---
	glClearColor :: proc(r, g, b, a: f32) ---
	glClear :: proc(mask: u32) ---
	glEnable :: proc(cap: u32) ---
	glScissor :: proc(x, y, w, h: i32) ---
	glReadPixels :: proc(x, y, w, h: i32, format, kind: u32, pixels: rawptr) ---
	glGetError :: proc() -> u32 ---
}

GL_COLOR_BUFFER_BIT :: 0x4000
GL_SCISSOR_TEST :: 0x0C11
GL_RGBA :: 0x1908
GL_UNSIGNED_BYTE :: 0x1401
GL_RENDERER :: 0x1F01
GL_VERSION :: 0x1F02

probe_video :: proc(interactive: bool) -> bool {
	if sdl.Init({.VIDEO}) != 0 { fmt.eprintln(sdl.GetError()); return false }
	defer sdl.Quit()
	if sdl.GL_SetAttribute(.CONTEXT_PROFILE_MASK, i32(sdl.GLprofile.ES)) != 0 ||
	   sdl.GL_SetAttribute(.CONTEXT_MAJOR_VERSION, 2) != 0 ||
	   sdl.GL_SetAttribute(.CONTEXT_MINOR_VERSION, 0) != 0 { return false }
	if interactive && !strings.equal_fold(string(sdl.GetCurrentVideoDriver()), "KMSDRM") {
		fmt.eprintln("Device test requires SDL_VIDEODRIVER=kmsdrm")
		return false
	}
	width, height :: 1024, 600
	flags := sdl.WINDOW_OPENGL
	if interactive { flags += sdl.WINDOW_FULLSCREEN_DESKTOP }
	win := sdl.CreateWindow("Touch probe", 0, 0, width, height, flags)
	if win == nil { fmt.eprintln(sdl.GetError()); return false }
	defer sdl.DestroyWindow(win)
	ctx := sdl.GL_CreateContext(win)
	if ctx == nil { fmt.eprintln(sdl.GetError()); return false }
	defer sdl.GL_DeleteContext(ctx)
	fmt.println("SDL", sdl.GetCurrentVideoDriver(), glGetString(GL_VERSION), glGetString(GL_RENDERER))

	if !interactive {
		tap: sdl.Event
		tap.tfinger = {type = .FINGERDOWN, x = 0.25, y = 0.75}
		if !sdl.PushEvent(&tap) { return false }
	}
	touch_frame := false
	touched := false
	x, y: f32 = 0.5, 0.5
	glEnable(GL_SCISSOR_TEST)
	for {
		event: sdl.Event
		for sdl.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT, .KEYDOWN:
				return false
			case .FINGERDOWN, .FINGERMOTION:
				id := event.tfinger.touchId
				if interactive && (id == sdl.MOUSE_TOUCH_ID || sdl.GetTouchDeviceType(id) != .DIRECT) { continue }
				x, y = event.tfinger.x, event.tfinger.y
				if event.type == .FINGERDOWN {
					if interactive && touch_frame && x > 0.9 && y < 0.1 { return true }
					touched = true
				}
			}
		}
		w, h: i32
		sdl.GL_GetDrawableSize(win, &w, &h)
		if w != width || h != height {
			fmt.eprintln("Expected 1024x600 drawable, got", w, h)
			return false
		}
		glScissor(0, 0, w, h)
		glClearColor(0.03, 0.14, 0.22, 1)
		glClear(GL_COLOR_BUFFER_BIT)
		glScissor(i32(x*f32(w))-20, i32((1-y)*f32(h))-20, 40, 40)
		glClearColor(1, 0.8, 0.1, 1)
		glClear(GL_COLOR_BUFFER_BIT)
		if touched {
			pixel: [4]u8
			glReadPixels(clamp(i32(x*f32(w)), 0, w-1), clamp(i32((1-y)*f32(h)), 0, h-1), 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, &pixel)
			if pixel[0] < 240 || pixel[2] > 40 { return false }
		}
		if glGetError() != 0 { return false }
		sdl.GL_SwapWindow(win)
		if !interactive { return touched && x == 0.25 && y == 0.75 }
		if touched && !touch_frame {
			touch_frame = true
			fmt.println("Touch rendered. Tap the top-right corner to finish.")
		}
		sdl.Delay(16)
	}
}

main :: proc() {
	if len(os.args) > 2 || (len(os.args) == 2 && os.args[1] != "--interactive") {
		fmt.eprintln("Usage: probe [--interactive]")
		os.exit(2)
	}
	interactive := len(os.args) == 2 && os.args[1] == "--interactive"
	if !check_services() { fmt.eprintln("SQLite check failed"); os.exit(1) }
	if !check_text() { fmt.eprintln("Rubik check failed"); os.exit(1) }
	if !probe_video(interactive) { fmt.eprintln("SDL/GLES check failed"); os.exit(1) }
	fmt.println("Platform probe passed")
}
