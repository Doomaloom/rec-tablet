package classlist

import "core:fmt"
import "../../../domain"
import "../../../contracts"

configure :: proc(state: ^contracts.State, courses: []domain.Course, dates: []string, selected: string) -> []contracts.Row {
	state.header_action = "Date"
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
