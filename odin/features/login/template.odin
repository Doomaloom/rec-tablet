package login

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
		b := bounds(.Server)
		button.draw(s,b,"",{fill=theme.Surface,outlined=true,outline_ink=theme.Line,pressed=c.pressed==.Server})
		text.draw(s,{b.x+24,b.y+50,b.w-80,40},"Configure Share Server",{size=24,bold=true,ink=theme.Accent})
		text.draw(s,{b.x+24,b.y+90,b.w-80,32},"Set the server address for instructor login.",{size=17,ink=theme.Muted})
		button.icon(s,{b.x+b.w-56,b.y,40,b.h},.Next,theme.Accent)
	} else {
		design.panel(s,{240,8,544,536},theme.Surface,theme.Line,theme.Card_Radius,1)
		design.panel(s,{252,18,520,42},theme.Rail,0,theme.Control_Radius,0)
		text.draw(s,{266,18,152,42},"Rec Tablet",{size=21,bold=true,ink=theme.Rail_Text})
		text.draw(s,{422,18,336,42},"Enter your 6-digit instructor code",{size=18,center=true,ink=theme.Rail_Text})
		for i in 0..<6 {
			b := layout.cell(bounds(.None),i,6,1,8)
			active := i == c.length
			design.panel(s,b,active ? theme.Wash : theme.Background,active ? theme.Focus : theme.Line,
				theme.Control_Radius,active ? 3 : 1)
			if i < c.length { text.draw(s,b,string(c.code[i:i+1]),{size=30,center=true,bold=true}) }
		}
		for label,i in labels {
			id := Control(i+1)
			o := button.Options{size=28,fill=theme.Surface,ink=theme.Ink,outlined=true,outline_ink=theme.Border,disabled=c.busy,pressed=c.pressed==id}
			if id == .Clear || id == .Delete { o.fill,o.ink,o.size=theme.Background,theme.Accent,18 }
			if id == .Delete { o.icon = .Backspace }
			button.draw(s,bounds(id),label,o)
		}
		button.draw(s,bounds(.Submit),c.busy ? "Logging in…" : "Log in",
			{size=22,fill=theme.Accent,disabled=c.busy || c.length!=6,pressed=c.pressed==.Submit})
	}
	left: f32 = c.settings ? 60 : 4
	text.draw(s,{left,536,964-left,60},string(c.notice[:c.notice_len]),
		{size=16,minimum=14,center=true,max_lines=3,ink=c.error ? theme.Danger : theme.Muted})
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
		layout.panel(s,{0,0,layout.Content_Inset-layout.Gap/2,theme.Height},theme.Rail,0,0,0)
		button.draw(s,bounds(.Back),"",{icon=.Back,fill=theme.Rail_Item,ink=theme.Rail_Text,pressed=c.pressed==.Back})
		button.draw(s,bounds(.Home),"",{icon=.Home,fill=theme.Rail_Item,ink=theme.Rail_Text,pressed=c.pressed==.Home})
		title := layout.Rect{60,4,904,44}
		design.panel(s,title,theme.Surface,theme.Line,theme.Card_Radius,1)
		text.draw(s,title,"Device Setup",{size=25,bold=true,center=true})
	}
	compose(c,s)
}
