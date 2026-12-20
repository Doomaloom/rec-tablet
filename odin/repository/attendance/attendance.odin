package attendance

import st "../store"
import "../classes"

set_attendance :: proc(s: ^st.Store,person,lesson,status: string) -> string {
	if status != "present" && status != "absent" && status != "unmarked" {
		return "choose Present, Absent, or Unmarked"
	}
	if err := st.begin(s); err != "" { return err }
	_,err := classes.check_lesson(s,person,lesson)
	if err == "" {
		err = st.exec(s,"INSERT OR REPLACE INTO attendance VALUES (?,?,?,?)",lesson,person,status,st.now())
	}
	if err != "" { st.rollback(s); return err }
	return st.commit_attendance(s,lesson,person)
}

attendance_for :: proc(s: ^st.Store,lesson: string) -> (map[string]string,string) {
	rs,err := st.rows(s,"SELECT enrollment_id,status FROM attendance WHERE lesson_id=?",lesson)
	out := make(map[string]string,len(rs))
	for r in rs { out[st.str(r,"enrollment_id")] = st.str(r,"status") }
	return out,err
}

// today uses the device's local date. Only active swimmers without a final
// mark become absent. Preserve checked entries and historical inactive rows.
mark_past_attendance_absent :: proc(s: ^st.Store,lesson,today: string) -> string {
	if err := st.begin(s); err != "" { return err }
	l,err := st.one(s,"SELECT course_id,date FROM lessons WHERE id=?",lesson)
	if err == "" && st.str(l,"date") < today {
		err = st.exec(s,`INSERT INTO attendance(lesson_id,enrollment_id,status,updated_at)
			SELECT ?,e.id,'absent',? FROM enrollments e WHERE e.course_id=? AND e.active=1
			ON CONFLICT(lesson_id,enrollment_id) DO UPDATE SET status='absent',
			updated_at=excluded.updated_at WHERE attendance.status='unmarked'`,lesson,st.now(),st.str(l,"course_id"))
	}
	if err != "" { st.rollback(s); return err }
	return st.commit(s)
}
