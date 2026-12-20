// Local UI harness. No network or durable store is attached.
package main

import "core:fmt"
import "core:os"
import "../platform/sdl"
import "../platform/gles"
import "../platform/fonts"
import "../shared/ui/layout"
import "../shared/ui/theme"
import "../shared/components/textinput"
import "../features/login"

Demo :: struct {
	pending, due: u64,
	dirty: bool,
	server: textinput.Input,
}

changed :: proc(data: rawptr) { (cast(^Demo)data).dirty = true }
request :: proc(data: rawptr, code: [6]u8, id: u64) {
	d := cast(^Demo)data
	d.pending, d.due = id, sdl.ticks()+350
}
cancel :: proc(data: rawptr) { (cast(^Demo)data).pending = 0 }
server :: proc(data: rawptr) -> string { return textinput.value(&(cast(^Demo)data).server) }
save :: proc(data: rawptr, url: string) -> string {
	d := cast(^Demo)data
	d.server = {}
	if !textinput.insert(&d.server,url) { return "Invalid server URL." }
	return ""
}

screenshot :: proc(w: ^sdl.Window, path: string) -> string {
	if w.width != 1024 || w.height != 600 { return "Screenshot requires a 1024 × 600 drawable" }
	header :: "P6\n1024 600\n255\n"
	pixels := make([][4]u8,1024*600)
	defer delete(pixels)
	gles.glReadPixels(0,0,1024,600,0x1908,0x1401,raw_data(pixels))
	if gles.glGetError() != 0 { return "Reading framebuffer failed" }
	ppm := make([]u8,len(header)+3*len(pixels))
	defer delete(ppm)
	copy(ppm,transmute([]u8)string(header))
	for pixel,i in pixels {
		offset := len(header)+3*((599-i/1024)*1024+i%1024)
		ppm[offset],ppm[offset+1],ppm[offset+2] = pixel[0],pixel[1],pixel[2]
	}
	if os.write_entire_file(path,ppm) != nil { return "Writing screenshot failed" }
	return ""
}

frame :: proc(w: ^sdl.Window, s: layout.Surface, c: ^login.Component, path: string = "") -> string {
	gles.begin(s.r,w.width,w.height,theme.Background)
	login.draw(c,s)
	if err := gles.end(s.r); err != "" { return err }
	if path != "" {
		if err := screenshot(w,path); err != "" { return err }
	}
	sdl.swap(w)
	return ""
}

tap :: proc(c: ^login.Component, id: login.Control, hold: u64 = 0) {
	b := login.bounds(id)
	x,y := b.x+b.w/2,b.y+b.h/2
	login.handle(c,{kind=.Down,x=x,y=y},10)
	login.tick(c,10+hold)
	login.handle(c,{kind=.Up,x=x,y=y},10+hold)
}

smoke :: proc(w: ^sdl.Window, s: layout.Surface, c: ^login.Component, d: ^Demo) -> string {
	for n in int(login.Control.One)..=int(login.Control.Nine) {
		tap(c,login.Control(n))
		if c.length != 1 || c.code[0] != '0'+u8(n) { return "Digit failed" }
		tap(c,.Delete)
	}
	tap(c,.Zero)
	tap(c,.Clear)
	if c.length != 0 { return "Clear failed" }
	for _ in 0..<6 { tap(c, .Zero) }
	if err := frame(w,s,c); err != "" { return err }
	tap(c,.Submit)
	if !c.busy || d.pending == 0 { return "Submit failed" }
	if err := frame(w,s,c); err != "" { return err }
	login.complete(c,d.pending,"Preview only. No code was sent.")
	if c.busy || !c.error { return "Failure feedback missing" }
	if err := frame(w,s,c); err != "" { return err }
	tap(c,.Clear,login.Hold_MS)
	if !c.settings || c.length != 6 { return "Hold failed" }
	tap(c,.Server)
	if !c.modal { return "Server setup failed" }
	if err := frame(w,s,c); err != "" { return err }
	tap(c,.Cancel)
	tap(c,.Back)
	if c.settings || c.modal { return "Back failed" }
	return ""
}

wait_time :: proc(c: ^login.Component, d: ^Demo, now: u64) -> i32 {
	if d.pending == 0 && c.pressed != .Clear { return -1 }
	deadline := d.due
	if c.pressed == .Clear {
		hold := c.down_ms + login.Hold_MS
		if d.pending == 0 || hold < deadline { deadline = hold }
	}
	return i32(max(0,i64(deadline)-i64(now)))
}

run :: proc() -> string {
	fullscreen, test := false,false
	path := ""
	for i := 1; i < len(os.args); i += 1 {
		switch os.args[i] {
		case "--fullscreen": fullscreen = true
		case "--smoke-test": test = true
		case "--screenshot":
			i += 1
			if i >= len(os.args) || os.args[i] == "" { return "Expected screenshot path" }
			path = os.args[i]
		case: return "Usage: preview [--fullscreen] [--smoke-test] [--screenshot PATH.ppm]"
		}
	}
	w: sdl.Window
	if err := sdl.open(&w,fullscreen); err != "" { return err }
	defer sdl.close(&w)
	r := new(gles.Renderer)
	defer free(r)
	if err := gles.init(r); err != "" { return err }
	defer gles.destroy(r)
	f := new(fonts.Cache)
	defer free(f)
	if err := fonts.init(f,r); err != "" { return err }
	defer fonts.destroy(f)
	s := layout.Surface{r,f}
	d: Demo
	c := login.Component{options={data=&d,login=request,cancel=cancel,server=server,save_server=save}}
	defer login.deactivate(&c)
	login.subscribe(&c,changed,&d)
	if err := frame(&w,s,&c,path); err != "" { return err }
	if test {
		if err := smoke(&w,s,&c,&d); err != "" { return err }
		fmt.println("Login smoke passed")
		return ""
	}
	if path != "" { return "" }
	sdl.start_text()
	defer sdl.stop_text()
	for {
		timeout := wait_time(&c,&d,sdl.ticks())
		e: sdl.Event
		if sdl.wait(&w,&e,timeout) {
			for {
				if e.kind == .Quit { return "" }
				if e.kind == .Redraw { d.dirty = true }
				login.handle(&c,e,sdl.ticks())
				if !sdl.poll(&w,&e) { break }
			}
		}
		now := sdl.ticks()
		login.tick(&c,now)
		if d.pending != 0 && now >= d.due {
			login.complete(&c,d.pending,"Preview only. No code was sent.")
			d.pending = 0
		}
		if d.dirty {
			d.dirty = false
			if err := frame(&w,s,&c); err != "" { return err }
		}
	}
}

main :: proc() {
	if err := run(); err != "" { fmt.eprintln(err); os.exit(1) }
}
