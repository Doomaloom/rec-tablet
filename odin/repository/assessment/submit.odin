package assessment

import "core:encoding/json"
import c "../../curriculum"
import d "../../domain"
import st "../store"

// Replace results only after the caller validates all marks. When correcting
// a submission, retain the previous complete answer set for the audit trail.
@(private)
write_results :: proc(s: ^st.Store,a: d.Attempt,k: ^c.Skill,marks: map[string]string,success: bool) -> string {
	if a.submitted_at != nil {
		prior,e := st.answers(s,a.id)
		if e != "" { return e }
		body,status := json.marshal(prior)
		if status != nil { return "invalid saved answers" }
		if err := st.exec(s,"INSERT INTO revisions(attempt_id,answers,saved_at) VALUES (?,?,?)",a.id,string(body),st.now()); err != "" { return err }
	}
	if err := st.exec(s,"DELETE FROM results WHERE attempt_id=?",a.id); err != "" { return err }
	for sub in k.subskills {
		if err := st.exec(s,"INSERT INTO results VALUES (?,?,?)",a.id,sub.id,marks[sub.id]); err != "" { return err }
	}
	if err := st.exec(s,"UPDATE attempts SET success=?,submitted_at=? WHERE id=?",success,st.now(),a.id); err != "" { return err }
	return st.exec(s,"DELETE FROM drafts WHERE attempt_id=?",a.id)
}

@(private)
submit_attempt :: proc(s: ^st.Store,id: string,pending_only: bool) -> (bool,string) {
	a,err := st.get_attempt(s,id)
	if err != "" { return false,err }
	if pending_only && a.submitted_at != nil { return false,st.NOT_FOUND }
	values,e := draft(s,id)
	if !pending_only && e == st.NOT_FOUND { return a.success,"" }
	if e != "" { return false,e }
	k,problem := st.skill(s,a.curriculum_version,a.skill_id)
	if problem != "" { return false,problem }
	for sub,status in values {
		if status == "" { continue }
		if err = d.validate_mark(k,sub,status); err != "" { return false,err }
	}
	// Unchecked criteria are saved as not yet on submission.
	normalized := make(map[string]string,len(k.subskills))
	for sub in k.subskills {
		normalized[sub.id] = "successful" if values[sub.id]=="successful" else "not_yet"
	}
	success,assessment_err := d.assess(k,normalized)
	if assessment_err != "" { return false,assessment_err }
	return success,write_results(s,a,k,normalized,success)
}

submit :: proc(s: ^st.Store,id: string) -> (success: bool,err: string) {
	if err = st.begin(s); err != "" { return false,err }
	success,err = submit_attempt(s,id,false)
	if err != "" { st.rollback(s); return false,err }
	return success,st.commit(s)
}

submit_attempts :: proc(s: ^st.Store,ids: []string) -> (err: string) {
	if len(ids)==0 { return "multi-student assessment has no attempts" }
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	seen: map[string]bool
	for id in ids {
		if seen[id] { return "an attempt was selected more than once" }
		seen[id] = true
		if _,err = submit_attempt(s,id,true); err != "" { return err }
	}
	return st.commit(s)
}
