package lessonmenu

import "../../../domain"
import "../../../platform/gles"
import "../../../shared/ui/button"
import "../../../contracts"
import "../../../shared/components/card"
import "../../../shared/ui/layout"
import "../../../shared/ui/text"
import "../../../shared/ui/theme"

configure :: proc(state: ^contracts.State, course: domain.Course) -> []contracts.Row {
	state.draw_row = draw_row
	state.columns, state.page_size = 2,4
	state.split_header = new(contracts.Split_Header)
	state.split_header^ = {course.level=="" ? course.name : course.level,course.time}
	rows := make([]contracts.Row,4)
	rows[0] = {id="attendance",label="Attendance"}
	rows[1] = {id="lesson_plan",label="Lesson Plan"}
	rows[2] = {id="skills",label="Skills"}
	rows[3] = {id="feedback_swimmers",label="Feedback"}
	return rows
}

draw_row :: proc(s: layout.Surface, box: layout.Rect, row: contracts.Row, pressed: bool) {
	b := card.draw(s,layout.inset(box,4),.Interactive,pressed)
	x,y := b.x+b.w/2-24,b.y+b.h/2-52
	strokes: []button.Segment
	switch row.id {
	case "attendance":
		strokes = {{8,4,4,4},{4,4,4,22},{4,22,20,22},{20,22,20,4},{20,4,16,4},
			{8,2,16,2},{16,2,16,6},{16,6,8,6},{8,6,8,2},{8,13,11,16},{11,16,16,10}}
	case "lesson_plan":
		strokes = {{2,4,8,4},{8,4,12,6},{12,6,16,4},{16,4,22,4},{22,4,22,19},
			{22,19,16,19},{16,19,12,21},{12,21,8,19},{8,19,2,19},{2,19,2,4},{12,6,12,21}}
	case "skills":
		strokes = {{3,20,21,20},{5,16,5,13},{12,16,12,8},{19,16,19,3}}
	case "feedback_swimmers":
		strokes = {{2,4,22,4},{22,4,22,17},{22,17,11,17},{11,17,5,22},{5,22,5,17},
			{5,17,2,17},{2,17,2,4},{7,9,17,9},{7,13,13,13}}
	}
	for p in strokes {
		gles.line(s.r,x+2*p[0],y+2*p[1],x+2*p[2],y+2*p[3],4,theme.Accent)
	}
	text.draw(s,{b.x,y+62,b.w,42},row.label,{size=27,minimum=16,bold=true,center=true})
}
