package classes

import "core:encoding/json"
import d "../../domain"
import "../../transfer"
import st "../store"

dates :: proc(s: ^st.Store) -> ([]string,string) {
	rs,err := st.rows(s,`SELECT DISTINCT date FROM lessons WHERE NOT EXISTS(SELECT 1 FROM sync_config)
		OR course_id IN(SELECT course_id FROM sync_scope) ORDER BY date`)
	out := make([]string,len(rs))
	for r,i in rs { out[i] = st.str(r,"date") }
	return out,err
}

course_from :: proc(r: st.Record) -> d.Course {
	return {st.str(r,"id"),st.str(r,"name"),st.str(r,"level"),st.str(r,"time"),
		st.str(r,"location"),st.str(r,"lesson_id"),st.str(r,"curriculum_version")}
}

get_course :: proc(s: ^st.Store,key: string) -> (d.Course,string) {
	r,err := st.one(s,"SELECT * FROM courses WHERE id=?",key)
	return course_from(r),err
}

list_courses :: proc(s: ^st.Store,date: string) -> ([]d.Course,string) {
	rs,err := st.rows(s,`SELECT c.*,l.id AS lesson_id FROM courses c JOIN lessons l ON l.course_id=c.id
		WHERE l.date=? AND (NOT EXISTS(SELECT 1 FROM sync_config) OR c.id IN(SELECT course_id FROM sync_scope))
		ORDER BY c.time,c.name`,date)
	out := make([]d.Course,len(rs))
	for r,i in rs { out[i] = course_from(r) }
	return out,err
}

enrollment_from :: proc(r: st.Record) -> d.Enrollment {
	return {st.str(r,"id"),st.str(r,"name"),st.str(r,"level"),st.str(r,"course_id"),
		st.str(r,"curriculum_version"),st.num(r,"active") != 0}
}

get_enrollment :: proc(s: ^st.Store,key: string) -> (d.Enrollment,string) {
	r,err := st.one(s,`SELECT e.*,s.name,c.curriculum_version FROM enrollments e
		JOIN swimmers s ON s.id=e.swimmer_id JOIN courses c ON c.id=e.course_id WHERE e.id=?`,key)
	return enrollment_from(r),err
}

list_roster :: proc(s: ^st.Store,course: string) -> ([]d.Enrollment,string) {
	rs,err := st.rows(s,`SELECT e.*,s.name FROM enrollments e JOIN swimmers s ON s.id=e.swimmer_id
		WHERE e.course_id=? ORDER BY e.active DESC,s.name COLLATE NOCASE`,course)
	out := make([]d.Enrollment,len(rs))
	for r,i in rs { out[i] = enrollment_from(r) }
	return out,err
}

check_lesson :: proc(s: ^st.Store,person,lesson: string) -> (d.Enrollment,string) {
	l,err := st.one(s,`SELECT course_id FROM lessons WHERE id=? AND
		(NOT EXISTS(SELECT 1 FROM sync_config) OR course_id IN(SELECT course_id FROM sync_scope))`,lesson)
	if err == st.NOT_FOUND { return {},"this class is no longer assigned; saved history is preserved" }
	if err != "" { return {},err }
	p,e := get_enrollment(s,person)
	if e != "" { return {},e }
	if p.course_id != st.str(l,"course_id") { return {},"the swimmer and lesson belong to different courses" }
	return p,""
}

lesson_plan :: proc(s: ^st.Store,lesson: string) -> (^transfer.LessonPlan,string) {
	r,err := st.one(s,"SELECT body FROM lesson_plans WHERE lesson_id=?",lesson)
	if err == st.NOT_FOUND { return nil,"" }
	if err != "" { return nil,err }
	plan := new(transfer.LessonPlan)
	if json.unmarshal(transmute([]byte)st.str(r,"body"),plan) != nil { return nil,"invalid lesson plan" }
	return plan,""
}
