package feature_assessment

import nav "../../navigation"
import "../../platform/sdl"
import "../../shared/ui/layout"
import "../../shared/ui/button"
import "../../shared/ui/theme"
import "../../shared/ui/text"

View :: struct {
	timed, live: bool,
	heat_summary: ^Control,
	heat_phase: Heat_Phase,
	heat_rows: []Heat_Row,
	c: ^Component,
	items: [dynamic]^Control,
	pressed: ^Control,
	hold_until: u64,
	title: [32]byte,
	update: proc(rawptr,string),
	target: rawptr,
}
Action :: enum { None,Select,Skill,Person,Page,Count,Choose,Group,Pass,Edit,Digit,Clear,Start,Toggle,Reset }
Control :: struct {
	c: ^Component,
	box: layout.Rect,
	row: ^nav.Row,
	label: string,
	style: button.Options,
	action: Action,
	page: ^int,
	value: int,
	released: u64,
}

split :: proc(b: layout.Rect,fraction: f32) -> (layout.Rect,layout.Rect) {
	w := (b.w-layout.Gap)*fraction
	return {b.x,b.y,w,b.h},{b.x+w+layout.Gap,b.y,b.w-w-layout.Gap,b.h}
}

add :: proc(v: ^View,b: layout.Rect,label: string,action: Action,style := button.Options{}) -> ^Control {
	item := new(Control)
	item^ = {c=v.c,box=b,label=label,action=action,style=style}
	append(&v.items,item)
	return item
}

draw :: proc(o: rawptr,s: layout.Surface) {
	v := (^View)(o)
	for item in v.items {
		if v.timed && draw_timed(v,s,item) { continue }
		style := item.style
		if r := item.row; r != nil {
			style.disabled,style.selected = r.disabled,r.selected
			style.segments,style.checks = r.progress_segments,r.success_checks
			style.progress_value,style.progress_total = r.progress_value,r.progress_total
			if r.fill != 0 { style.fill,style.ink,style.selectable = r.fill,theme.On_Action,false }
		}
		style.pressed = item == v.pressed
		if item.action == .None && style.fill == 0 {
			text.draw(s,item.box,item.label,{center=true,bold=true,size=max(22,style.size),ink=theme.Ink})
		} else { button.draw(s,item.box,item.label,style) }
	}
}

handle :: proc(o: rawptr,e: sdl.Event,now: u64) -> bool {
	v := (^View)(o)
	#partial switch e.kind {
	case .Down:
		v.pressed,v.hold_until = nil,0
		for item in v.items {
			if item.action == .None || item.style.disabled || (item.row != nil && item.row.disabled) { continue }
			if !layout.contains(item.box,e.x,e.y) { continue }
			v.pressed = item
			if item.row != nil && item.row.on_hold != nil { v.hold_until = now+item.row.hold_ms }
			return true
		}
	case .Move,.Up:
		item := v.pressed
		if item == nil { return false }
		if !layout.contains(item.box,e.x,e.y) { v.pressed,v.hold_until = nil,0; return true }
		if e.kind == .Up {
			if held(v,now) { return true }
			v.pressed,v.hold_until = nil,0
			if nav.frame(v.c.n).screen == .Timed_Heat && (item.action == .Select || item.action == .Toggle) {
				if !nav.busy(v.c.n) {
					item.released = e.timestamp_ms
					nav.run(v.c.n,activate,item)
				}
			}
			else if item.action == .Select { nav.select_row(v.c.n,item.row.id) }
			else if item.action == .Choose { nav.submit(v.c.n) }
			else { nav.run(v.c.n,activate,item) }
		}
		return true
	case:
	}
	return false
}

held :: proc(v: ^View,now: u64) -> bool {
	if v.hold_until == 0 || now < v.hold_until { return false }
	row := v.pressed.row
	v.pressed,v.hold_until = nil,0
	row.on_hold(row.hold_owner)
	return true
}
tick_hold :: proc(o: rawptr,now: u64) -> bool { return held((^View)(o),now) }

activate :: proc(o: rawptr) -> string {
	context.allocator = context.temp_allocator
	item := (^Control)(o)
	c,r := item.c,item.row
	f := nav.frame(c.n)
	switch item.action {
	case .Page: item.page^ = item.value
	case .Skill:
		p := (^nav.Parameters)(r.data)
		c.selected = nav.frame_store(c.n,r.id)
		return open_planned_skill(c,r.id,p.level,p.version)
	case .Person:
		if f.screen == .Class_Assessment {
			for a,i in c.class { if a.person_id == r.id { f.page = i; break } }
		} else if f.person != r.id { return open_person(c,r.id,true) }
	case .Count: c.multi.proposed = clamp(c.multi.proposed+item.value,1,max(1,len(c.multi.people)))
	case .Group: c.multi.active,c.multi.member_page = item.value,0
	case .Pass,.Edit: return edit_student(c,r.id,item.action == .Pass)
	case .Digit: enter_digit(c,item.value)
	case .Clear: c.heat.laps,c.heat.digits = 0,0
	case .Start: return start_heat(c)
	case .Toggle: toggle_clock(c,item.released)
	case .Select: return record_lap(c,r.id,item.released)
	case .Reset: return reset_heat(c)
	case .Choose,.None:
	}
	return ""
}
