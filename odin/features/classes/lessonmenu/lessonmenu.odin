package lessonmenu

import "../../../domain"
import "../../../contracts"

configure :: proc(state: ^contracts.State, course: domain.Course) -> []contracts.Row {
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
