package feature_classes

import "core:fmt"
import "core:mem/virtual"
import "../../platform/sdl"
import "../../shared/components/modalshell"
import "../../shared/components/actionbutton"
import "../../shared/ui/layout"
import "../../shared/ui/text"
import nav "../../navigation"
import "datepicker"

calendar_event :: proc(owner: rawptr,e: sdl.Event,now: u64) -> bool {
	cal := (^datepicker.Component)(owner)
	handled,delta := datepicker.handle(cal,e)
	if delta!=0 {
		n := (^nav.Controller)(cal.owner)
		c := (^Component)(n.features[.Dates].owner)
		c.month = clamp(cal.month+delta,12,119999)
		nav.refresh(n)
	}
	return handled
}

confirm_reset :: proc(owner: rawptr) {
	h := (^Hold)(owner)
	v := h.view
	n := v.c.n
	if n.closed || n.state.owner!=v || n.state.compose_overlay!=nil { return }
	context.allocator = virtual.arena_allocator(&n.screens[n.current])
	v.target = h.row
	v.prompt = fmt.aprintf("Delete all marked progress for all students in %s? This clears skill results, attempt history, and unfinished assessments across all lesson dates. This cannot be undone.",h.row.label)
	show(v)
}

confirm_logout :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	n := v.c.n
	if !n.closed && n.state.owner==v && n.state.compose_overlay==nil {
		v.target,v.prompt = {},""
		show(v)
	}
	return ""
}

show :: proc(v: ^View) {
	n := v.c.n
	n.state.compose_overlay,n.state.handle_body = overlay,modal_event
	nav.changed(n)
}

regions :: proc(v: ^View) -> modalshell.Regions {
	if v.prompt=="" { return modalshell.regions(520,200,52,true) }
	return modalshell.regions(600,340,52,true)
}

overlay :: proc(owner: rawptr,s: layout.Surface) {
	v := (^View)(owner)
	r := regions(v)
	reset := v.prompt!=""
	modalshell.draw(s,r,reset ? "Delete class progress?" : "Log out of this tablet?")
	text.draw(s,r.body,v.prompt,{size=18,minimum=14})
	actionbutton.draw(s,layout.cell(r.footer,0,2,1,8),"Cancel",{variant=.Outline,size=.Large,pressed=v.pressed==1})
	actionbutton.draw(s,layout.cell(r.footer,1,2,1,8),reset ? "Delete progress" : "Log out",{variant=reset ? .Danger : .Primary,size=.Large,pressed=v.pressed==2})
}

modal_event :: proc(owner: rawptr,e: sdl.Event,now: u64) -> bool {
	v := (^View)(owner)
	n := v.c.n
	if n.closed || n.state.owner!=v || n.state.compose_overlay==nil { return false }
	r := regions(v)
	hit := 0
	for i in 0..<2 {
		if layout.contains(layout.cell(r.footer,i,2,1,8),e.x,e.y) { hit=i+1 }
	}
	#partial switch e.kind {
	case .Down: v.pressed=hit
	case .Move: if hit!=v.pressed { v.pressed=0 }
	case .Back,.Up:
		pressed := v.pressed
		v.pressed=0
		if e.kind==.Up && (hit==0 || hit!=pressed) { return true }
		n.state.compose_overlay,n.state.handle_body = nil,nil
		if e.kind==.Up && hit==2 {
			if v.prompt=="" { v.c.logout(v.c.owner) } else { nav.run(n,reset_progress,v) }
		} else { nav.changed(n) }
	}
	return true
}
