package roster

import "../../../contracts"
import "../../../shared/ui/button"
import "../../../shared/ui/layout"
import "../../../shared/ui/text"
import "../../../shared/ui/theme"

draw_row :: proc(s: layout.Surface, b: layout.Rect, row: contracts.Row, pressed: bool) {
	fill, stroke: u32 = theme.Surface, theme.Line
	if pressed { fill, stroke = theme.Wash, theme.Accent }
	layout.panel(s,b,fill,stroke,theme.Card_Radius,1)

	// Reserve a fixed column so long swimmer names never obscure the mark.
	name := (^Labels)(row.data).name
	text.draw(s,{b.x+12,b.y+4,b.w-144,b.h-8},name,{size=20,minimum=16,max_lines=2,bold=true,ink=theme.Ink})
	status := "Unmarked"
	color: u32 = theme.Muted
	icon := button.Icon.None
	switch row.status {
	case "present": status,color,icon = "Present",theme.Success,.Check
	case "absent": status,color,icon = "Absent",theme.Warning,.Close
	}
	x := b.x+b.w-120
	if icon != .None { button.icon(s,{x,b.y,22,b.h},icon,color) }
	text.draw(s,{x+24,b.y,90,b.h},status,{size=16,minimum=14,max_lines=1,bold=true,ink=color})
}
