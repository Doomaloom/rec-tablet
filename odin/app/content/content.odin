package content

import "../internal/geometry"
import "../../contracts"
import "../../shared/ui/layout"
import "../../shared/ui/text"
import "../../shared/ui/theme"

compose :: proc(p: ^geometry.Plan, s: ^contracts.State) {
	if s.compose_body != nil { return }
	body := contracts.body_rect(s)
	columns := max(1,s.columns)
	rows := (max(s.page_size,len(s.rows))+columns-1)/columns
	for row,i in s.rows {
		geometry.add(p,{box=layout.cell(body,i,columns,rows),id=row.id,
		                label=row.label,kind=.Row,owner=row.hold_owner == nil ? s.owner : row.hold_owner,hold=row.on_hold,hold_ms=row.hold_ms,
		                style={disabled=row.disabled,selected=row.selected,fill=row.fill,
		                       progress_value=row.progress_value,progress_total=row.progress_total,
		                       segments=row.progress_segments,checks=row.success_checks,size=20,minimum=12,max_lines=-1}})
	}
}

draw :: proc(surface: layout.Surface, s: ^contracts.State) {
	if s.compose_body != nil { s.compose_body(s.owner,surface); return }
	if len(s.rows) == 0 {
		text.draw(surface,contracts.body_rect(s),s.empty,{center=true,ink=theme.Muted,size=20})
	}
}
