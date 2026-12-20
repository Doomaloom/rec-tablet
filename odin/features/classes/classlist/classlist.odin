package classlist

import "core:fmt"
import "../../../shared/ui/button"
import "../../../domain"
import "../../../contracts"
import "../../../shared/components/card"
import "../../../shared/ui/layout"
import "../../../shared/ui/text"
import "../../../shared/ui/theme"

configure :: proc(state: ^contracts.State, courses: []domain.Course, dates: []string, selected: string) -> []contracts.Row {
	state.header_action = "Date"
	state.draw_row = draw_row
	state.columns, state.page_size = 2,6
	for date,i in dates {
		if date == selected {
			state.split_header = new(contracts.Split_Header)
			state.split_header^ = {state.title,fmt.aprintf("Class %d/%d",i+1,len(dates))}
			break
		}
	}
	state.empty = "No classes scheduled. Choose Date to view other lessons."
	if len(dates)==0 { state.empty = "No classes available for this instructor." }
	rows := make([]contracts.Row,len(courses))
	for &course,i in courses {
		rows[i] = {id=course.id,label=fmt.aprintf("%s · %s",course.name,course.time),data=&course}
	}
	return rows
}

draw_row :: proc(s: layout.Surface, box: layout.Rect, row: contracts.Row, pressed: bool) {
	course := (^domain.Course)(row.data)
	b := card.draw(s,layout.inset(box,4),.Interactive,pressed)
	button.icon(s,{b.x+b.w-24,b.y,24,b.h},.Next,theme.Accent)
	b.w -= 36
	if course.time == "" {
		text.draw(s,b,course.name,{size=25,minimum=13,bold=true})
		return
	}
	title := text.Options{size=25,minimum=13,bold=true}
	name := layout.Rect{b.x,b.y,b.w,b.h-36}
	lines := text.fit(s,name,course.name,title)
	name.h = min(name.h,lines.step*f32(lines.count)+1)
	name.y += (b.h-name.h-36)/2
	text.draw(s,name,course.name,title)
	text.draw(s,{b.x,name.y+name.h+6,b.w,30},course.time,{size=20,minimum=13,ink=theme.Muted})
}
