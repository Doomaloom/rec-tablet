package login

import "core:math"
import "../../platform/sdl"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import "../../shared/ui/text"
import "../../shared/ui/button"
import "../../shared/components/design"
import "../../shared/components/actionbutton"
import "../../shared/components/modalshell"
import "../../shared/components/textinput"
import "../../shared/components/field"

Control :: enum { None, One, Two, Three, Four, Five, Six, Seven, Eight, Nine, Clear, Zero, Delete, Submit, Back, Home, Server, Cancel, Save, Close }
@(private)
labels := [12]string{"1","2","3","4","5","6","7","8","9","Clear","0","Delete"}
Hold_MS :: 3000

modal_regions :: proc() -> modalshell.Regions { return modalshell.regions(600, 276, 52) }

bounds :: proc(id: Control) -> layout.Rect {
	keys := layout.Rect{252,68,520,464}
	#partial switch id {
	case .None: return layout.cell(keys,0,1,6)
	case .Submit: return layout.cell(keys,5,1,6)
	case .Back: return {4,4,52,294}
	case .Home: return {4,302,52,294}
	case .Server: return layout.cell({60,52,904,544},0,1,3)
	case .Close: return modal_regions().close
	case .Save: return layout.cell(modal_regions().footer,1,2,1,8)
	case .Cancel: return layout.cell(modal_regions().footer,0,2,1,8)
	}
	return layout.cell(keys, int(id)+2,3,6)
}

hit :: proc(c: ^Component, x,y: f32) -> Control {
	if c.closed || c.busy { return .None }
	first, last := Control.One, Control.Submit
	if c.modal {
		if modalshell.dismisses(modal_regions(),x,y) { return .Close }
		first,last = .Cancel,.Save
	} else if c.settings { first,last = .Back,.Server }
	for n in int(first)..=int(last) {
		id := Control(n)
		if id == .Submit && c.length != 6 { continue }
		if layout.contains(bounds(id),x,y) { return id }
	}
	return .None
}

tick :: proc(c: ^Component, now: u64) {
	if c.pressed == .Clear && now-c.down_ms >= Hold_MS {
		c.pressed = .None
		open_setup(c)
	}
}

activate :: proc(c: ^Component, id: Control) {
	#partial switch id {
	case .Clear: clear(c)
	case .Delete: erase(c)
	case .Submit: submit(c)
	case .Back, .Close, .Cancel: back(c)
	case .Home: home(c)
	case .Server:
		c.server = {focused=true}
		if c.options.server != nil && !textinput.insert(&c.server,c.options.server(c.options.data)) {
			fail(c,"Server URL exceeds the input limit or contains invalid characters.")
			return
		}
		c.modal = true
		inform(c,"")
	case .Save:
		c.modal = false
		if c.options.save_server != nil {
			if err := c.options.save_server(c.options.data,textinput.value(&c.server)); err != "" {
				fail(c,err)
				return
			}
		}
		inform(c,"")
	case:
		if id >= .One && id <= .Delete { digit(c,labels[int(id)-1]) }
	}
}

handle :: proc(c: ^Component, event: sdl.Event, now: u64) {
	if c.closed || c.busy { return }
	e := event
	#partial switch e.kind {
	case .Back: back(c)
	case .Enter:
		if c.modal { activate(c,.Save) } else { submit(c) }
	case .Text:
		if c.modal {
			if textinput.insert(&c.server,sdl.input(&e)) { refresh(c) }
		} else { digit(c,sdl.input(&e)) }
	case .Edit:
		if c.modal {
			textinput.edit(&c.server,textinput.Key(e.key))
			refresh(c)
		} else if e.key == .Backspace { erase(c) }
	case .Down:
		c.pressed, c.down_ms = hit(c,e.x,e.y), now
		refresh(c)
	case .Move, .Up:
		if c.pressed == .None { return }
		if hit(c,e.x,e.y) != c.pressed {
			c.pressed = .None
			refresh(c)
			return
		}
		tick(c,now)
		if e.kind == .Move || c.pressed == .None { return }
		id := c.pressed
		c.pressed = .None
		activate(c,id)
		refresh(c)
	}
}

compose :: proc(owner: rawptr, s: layout.Surface) {
	c := cast(^Component)owner
	if c.settings {
		button.draw(s,bounds(.Server),"Configure Share Server",{pressed=c.pressed==.Server})
	} else {
		for i in 0..<6 {
			b := layout.cell(bounds(.None),i,6,1,8)
			// Fyne centers its 2 px stroke on the rectangle boundary.
			design.panel(s,layout.inset(b,-1),theme.White,theme.Blue,9,2)
			if i < c.length { text.draw(s,b,string(c.code[i:i+1]),{size=30,center=true,bold=true}) }
		}
		for label,i in labels {
			id := Control(i+1)
			o := button.Options{size=26,disabled=c.busy,pressed=c.pressed==id}
			if id == .Clear || id == .Delete { o.fill,o.ink,o.size=theme.White,theme.Navy,18 }
			if id == .Delete { o.icon = .Backspace }
			// Match the reference painter's independent pixel rounding.
			b := bounds(id)
			b.x, b.w = math.round(b.x), math.round(b.w)
			button.draw(s,b,label,o)
		}
		button.draw(s,bounds(.Submit),c.busy ? "Logging in…" : "Log in",
			{size=22,fill=theme.Navy,disabled=c.busy || c.length!=6,pressed=c.pressed==.Submit})
	}
	left: f32 = c.settings ? 60 : 4
	text.draw(s,{left,536,964-left,60},string(c.notice[:c.notice_len]),
		{size=16,minimum=14,center=true,max_lines=3,ink=c.error ? theme.Red : theme.Navy})
	if c.modal {
		r := modal_regions()
		modalshell.draw(s,r,"Share Server")
		b := field.draw(s,r.body,{label="Server URL"})
		b.h = 52
		textinput.draw(s,b,&c.server)
		actionbutton.draw(s,bounds(.Cancel),"Cancel",{variant=.Outline,pressed=c.pressed==.Cancel})
		actionbutton.draw(s,bounds(.Save),"Save",{pressed=c.pressed==.Save})
	}
}

// Standalone chrome for preview hosts without a persistent application shell.
draw :: proc(c: ^Component, s: layout.Surface) {
	if c.settings {
		button.draw(s,bounds(.Back),"",{icon=.Back,fill=theme.alpha(theme.Navy,25),ink=theme.Blue,pressed=c.pressed==.Back})
		button.draw(s,bounds(.Home),"",{icon=.Home,fill=theme.alpha(theme.Navy,25),ink=theme.Blue,pressed=c.pressed==.Home})
		title := layout.Rect{60,4,904,44}
		design.panel(s,title,theme.White,0,theme.Card_Radius,0)
		text.draw(s,title,"Device Setup",{size=25,bold=true,center=true})
	}
	compose(c,s)
}
