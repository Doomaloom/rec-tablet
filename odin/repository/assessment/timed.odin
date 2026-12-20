package assessment

import d "../../domain"
import st "../store"

new_timed_heat :: proc(s: ^st.Store,people: []string,lesson,key: string,laps: int) -> (out: []d.Timed_Participant,err: string) {
	if len(people)==0 { return nil,"select at least one swimmer" }
	if laps<1 || laps>999 { return nil,"laps must be between 1 and 999" }
	if err = st.begin(s); err != "" { return nil,err }
	defer if err != "" { st.rollback(s) }
	out = make([]d.Timed_Participant,len(people))
	for person,i in people {
		a,e := prepare(s,person,lesson,key,true)
		if e != "" { return nil,e }
		err = st.exec(s,"INSERT INTO timed_attempts(attempt_id,laps_required) VALUES (?,?)",a.attempt_id,laps)
		if err != "" { return nil,err }
		out[i] = {attempt_id=a.attempt_id,enrollment_id=person,person_id=person,name=a.name,laps_required=laps}
	}
	if err = st.commit_local(s); err != "" { return nil,err }
	return out,""
}

record_timed_lap :: proc(s: ^st.Store,id: string) -> (completed: int,err: string) {
	if err = st.begin(s); err != "" { return 0,err }
	defer if err != "" { st.rollback(s) }
	r,e := st.one(s,`UPDATE timed_attempts SET laps_completed=CASE WHEN laps_completed<laps_required THEN laps_completed+1 ELSE laps_completed END
		WHERE attempt_id=?1 RETURNING laps_completed,
		EXISTS(SELECT 1 FROM attempts WHERE id=?1 AND submitted_at IS NULL) pending`,id)
	if e != "" { return 0,e }
	completed = st.num(r,"laps_completed")
	if st.num(r,"pending")!=0 { return completed,st.commit_local(s) }
	return completed,st.commit(s)
}

reset_timed_heat :: proc(s: ^st.Store,ids: []string) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	local := true
	for id in ids {
		r,e := st.one(s,`UPDATE timed_attempts SET laps_completed=0,elapsed_ms=0 WHERE attempt_id=?1
			RETURNING EXISTS(SELECT 1 FROM attempts WHERE id=?1 AND submitted_at IS NULL) pending`,id)
		if e == st.NOT_FOUND { continue }
		if e != "" { return e }
		if st.num(r,"pending")==0 { local = false }
	}
	if local { return st.commit_local(s) }
	return st.commit(s)
}

save_timed_heat :: proc(s: ^st.Store,results: []d.Timed_Result) -> (err: string) {
	if len(results)==0 { return "heat has no swimmers" }
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	for result in results {
		if result.laps_required<1 || result.laps_completed<0 || result.laps_completed>result.laps_required || result.elapsed_ms<0 {
			return "invalid timed result"
		}
		a,e := st.get_attempt(s,result.attempt_id)
		if e != "" { return e }
		if a.submitted_at != nil { return st.NOT_FOUND }
		_,err = st.one(s,`UPDATE timed_attempts SET laps_completed=?,elapsed_ms=?
			WHERE attempt_id=? AND laps_required=? RETURNING attempt_id`,
			result.laps_completed,result.elapsed_ms,a.id,result.laps_required)
		if err != "" { return err }
		k,problem := st.skill(s,a.curriculum_version,a.skill_id)
		if problem != "" { return problem }
		marks := make(map[string]string,len(k.subskills))
		for sub in k.subskills { marks[sub.id] = "successful" if result.success else "not_yet" }
		if err = write_results(s,a,k,marks,result.success); err != "" { return err }
	}
	return st.commit(s)
}

discard_timed_heat :: proc(s: ^st.Store,ids: []string) -> string {
	return discard(s,ids,true)
}
