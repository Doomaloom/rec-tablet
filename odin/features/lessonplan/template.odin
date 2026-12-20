package lessonplan

import "../../platform/sdl"
import "../../platform/gles"
import "../../shared/ui/layout"
import "../../shared/ui/button"
import "../../platform/fonts"
import "../../shared/ui/theme"
import nav "../../navigation"

choice :: proc(v: ^View,i: int) -> layout.Rect {
	return {v.right.x,v.details.y+v.details.h+f32(i)*52,v.right.w,48}
}

start :: proc(v: ^View) -> layout.Rect {
	return {v.right.x,v.right.y+v.right.h-64,v.right.w,64}
}

compose :: proc(owner: rawptr,s: layout.Surface) {
	v := (^View)(owner)
	for row,i in v.rows {
		button.draw(s,layout.cell(v.left,i,1,6),row.label,{selectable=true,selected=row.selected,pressed=v.pressed==i+1,minimum=16})
	}
	if v.right.w==0 { return }
	b := v.details
	measure_details(v,s.f)
	layout.panel(s,b,theme.Surface,theme.Line,theme.Card_Radius,1)
	gles.clip(s.r,b.x+1,b.y+1,b.w-2,b.h-2)
	for line in visible_lines(v) {
		fonts.draw(s.f,line.value,b.x+12,b.y+line.y-v.scroll+1,20,line.bold ? theme.Selected_Text : theme.Ink,line.bold)
	}
	gles.unclip(s.r)
	if len(v.choices)>1 {
		for row,i in v.choices {
			button.draw(s,choice(v,i),row.label,{size=18,minimum=14,selectable=true,selected=v.selected==i,pressed=v.pressed==i+7})
		}
	}
	button.draw(s,start(v),"Start marking",{disabled=!v.enabled,pressed=v.pressed == -1})
}

hit :: proc(v: ^View,x,y: f32) -> int {
	for _,i in v.rows { if layout.contains(layout.cell(v.left,i,1,6),x,y) { return i+1 } }
	if v.right.w==0 { return 0 }
	if layout.contains(v.details,x,y) { return -2 }
	if v.enabled && layout.contains(start(v),x,y) { return -1 }
	if len(v.choices)>1 {
		for _,i in v.choices { if layout.contains(choice(v,i),x,y) { return i+7 } }
	}
	return 0
}

handle :: proc(owner: rawptr,e: sdl.Event,now: u64) -> bool {
	v := (^View)(owner)
	id := hit(v,e.x,e.y)
	#partial switch e.kind {
	case .Down: v.pressed,v.last_y=id,e.y; return id!=0
	case .Move,.Up:
		if v.pressed==0 { return false }
		if v.pressed == -2 {
			v.scroll = clamp(v.scroll+v.last_y-e.y,0,v.max_scroll)
			v.last_y=e.y
			if e.kind==.Up { v.pressed=0 }
			return true
		}
		if id!=v.pressed { v.pressed=0; return true }
		if e.kind==.Move { return true }
		v.pressed=0
		if id == -1 {
			nav.run(v.c.n,launch,v)
		} else if id>=7 {
			v.selected=id-7
			nav.run(v.c.n,choose_component,v)
		} else { nav.select_row(v.c.n,v.rows[id-1].id) }
		return true
	}
	return false
}

launch :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	return v.c.start(v.c.owner,v.choices[v.selected].id,v.level,v.version)
}
