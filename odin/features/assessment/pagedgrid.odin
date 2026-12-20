package feature_assessment

import nav "../../navigation"
import "../../shared/ui/layout"
import "../../shared/ui/theme"

page_slice :: proc(v: ^View,b: ^layout.Rect,rows: []nav.Row,capacity: int,page: ^int) -> []nav.Row {
	last := max(0,(len(rows)-1)/capacity)
	page^ = clamp(page^,0,last)
	if last > 0 {
		for direction in ([2]int{-1,1}) {
			x := direction < 0 ? b.x : b.x+b.w-64
			item := add(v,{x,b.y+b.h-44,64,44},"",.Page,{icon=direction < 0 ? .Back : .Next,fill=theme.Surface,ink=theme.Accent,outlined=true,outline_ink=theme.Border})
			item.page,item.value = page,clamp(page^+direction,0,last)
		}
		b.h -= 48
	}
	start := page^*capacity
	return rows[start:min(start+capacity,len(rows))]
}

grid :: proc(v: ^View,bounds: layout.Rect,rows: []nav.Row,columns,count: int,page: ^int,action: Action,gap: f32 = layout.Gap,max_lines := 2) {
	b := bounds
	b.y += layout.Gap
	b.h -= layout.Gap
	visible := page_slice(v,&b,rows,columns*count,page)
	if len(visible) == 0 { add(v,b,"No swimmers available.",.None); return }
	for &row,i in visible {
		item := add(v,layout.cell(b,i,columns,count,gap),row.label,action,{size=18,minimum=16,selectable=true,max_lines=max_lines})
		item.row,item.value = &row,page^*columns*count+i
	}
}
