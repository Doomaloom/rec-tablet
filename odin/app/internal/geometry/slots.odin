package geometry

import "../../../contracts"
import "../../../shared/ui/layout"
import "../../../shared/ui/button"
import "../../../shared/ui/theme"

Control :: struct {
	box: layout.Rect,
	label, id: string,
	style: button.Options,
	owner: rawptr,
	run: contracts.Action,
	hold: contracts.Callback,
	hold_ms: u64,
	kind: enum {Action, Row, Previous, Next, Title, Dismiss},
}

Plan :: struct {
	items: [128]Control,
	count: int,
}

add :: proc(p: ^Plan, item: Control) {
	assert(p.count < len(p.items), "Too many visible shell controls")
	p.items[p.count] = item
	p.count += 1
}

rail :: proc(index, count: int, right: bool) -> layout.Rect {
	x: f32 = right ? theme.Width-layout.Outer_Margin-layout.Rail_Width : layout.Outer_Margin
	return layout.cell({x,layout.Outer_Margin,layout.Rail_Width,theme.Height-2*layout.Outer_Margin},index,1,count)
}

rail_control :: proc(a: contracts.Rail_Action, owner: rawptr, b: layout.Rect, nav := false) -> Control {
	fill := a.fill
	if fill == 0 { fill = nav ? theme.alpha(theme.Navy,25) : theme.Background }
	return {box=b, label=a.label, id=a.id, run=a.run, owner=owner,
	        style={fill=fill, ink=a.ink == 0 ? theme.Blue : a.ink, icon=a.icon,
	               size=a.font_size > 0 ? a.font_size : 32, minimum=12}}
}

track :: proc(s: ^contracts.State) -> (layout.Rect, layout.Rect) {
	b := contracts.body_rect(s)
	bar := layout.Rect{theme.Width-layout.Outer_Margin-layout.Rail_Width-20,b.y,12,b.h}
	count := max(1,s.page_count)
	return bar, layout.cell(bar,clamp(s.page,0,count-1),1,count,0)
}

heading :: proc(s: ^contracts.State) -> layout.Rect {
	left := contracts.header_left(s)
	return {left,layout.Outer_Margin,max(0, theme.Width-layout.Content_Inset-left),contracts.header_height(s)}
}
