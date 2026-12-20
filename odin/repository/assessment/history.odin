package assessment

import "core:fmt"
import d "../../domain"
import st "../store"

progress :: proc(s: ^st.Store,person,key,version: string) -> (d.Progress,string) {
	r,err := st.one(s,`SELECT COUNT(*) assessed,COALESCE(SUM(success),0) successes FROM attempts
		WHERE enrollment_id=? AND skill_id=? AND curriculum_version=? AND submitted_at IS NOT NULL`,person,key,version)
	if err != "" { return {},err }
	old,e := st.translated_attempts(s,person,key,version)
	if e != "" { return {},e }
	successes := st.num(r,"successes")
	for t in old { if t.success { successes += 1 } }
	return d.calculate_progress(st.num(r,"assessed")+len(old),successes),""
}

// The filter and table names are internal constants. Bound IDs always stay
// outside the SQL text. Child rows must be removed before their attempts.
@(private)
remove_history :: proc(s: ^st.Store,filter,key: string) -> string {
	for table in ([]string{"revisions","results","drafts","timed_attempts"}) {
		sql := fmt.aprintf("DELETE FROM %s WHERE attempt_id IN (%s)",table,filter)
		if err := st.exec(s,sql,key); err != "" { return err }
	}
	return st.exec(s,fmt.aprintf("DELETE FROM attempts WHERE id IN (%s)",filter),key)
}

reset_class_progress :: proc(s: ^st.Store,course: string) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	if _,err = st.one(s,"SELECT id FROM courses WHERE id=?",course); err != "" { return err }
	filter :: "SELECT a.id FROM attempts a JOIN enrollments e ON e.id=a.enrollment_id WHERE e.course_id=?"
	if err = remove_history(s,filter,course); err != "" { return err }
	return st.commit(s)
}

discard_attempt :: proc(s: ^st.Store,id: string) -> string {
	return discard_attempts(s,[]string{id})
}

discard_attempts :: proc(s: ^st.Store,ids: []string) -> string {
	return discard(s,ids,false)
}

@(private)
discard :: proc(s: ^st.Store,ids: []string,timed: bool) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	for id in ids {
		if _,err = st.one(s,"SELECT id FROM attempts WHERE id=? AND submitted_at IS NULL",id); err != "" { return err }
		if timed {
			if _,err = st.one(s,"SELECT attempt_id FROM timed_attempts WHERE attempt_id=?",id); err != "" { return err }
		}
		if err = remove_history(s,"SELECT ?",id); err != "" { return err }
	}
	return st.commit_local(s)
}

discard_multi_attempts :: proc(s: ^st.Store,attempts: []d.Multi_Attempt) -> (err: string) {
	if len(attempts)==0 { return "multi-student assessment has no attempts" }
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	for a in attempts {
		if _,err = st.one(s,"SELECT id FROM attempts WHERE id=? AND submitted_at IS NULL",a.attempt_id); err != "" { return err }
		if a.created {
			err = remove_history(s,"SELECT ?",a.attempt_id)
		} else {
			err = save_draft(s,a.attempt_id,a.original_answers)
		}
		if err != "" { return err }
	}
	return st.commit_local(s)
}

remove_latest_success :: proc(s: ^st.Store,person,key,version: string) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	r,e := st.one(s,`SELECT id,submitted_at FROM attempts WHERE enrollment_id=? AND skill_id=?
		AND curriculum_version=? AND submitted_at IS NOT NULL AND success=1
		ORDER BY submitted_at DESC,created_at DESC,rowid DESC LIMIT 1`,person,key,version)
	if e != "" && e != st.NOT_FOUND { return e }
	id,newest := st.str(r,"id"),st.str(r,"submitted_at")
	old,problem := st.translated_attempts(s,person,key,version)
	if problem != "" { return problem }
	for t in old {
		if t.success && (id=="" || t.submitted_at>newest) { id,newest = t.source_id,t.submitted_at }
	}
	if id == "" { return st.NOT_FOUND }
	if err = remove_history(s,"SELECT ?",id); err != "" { return err }
	return st.commit(s)
}
