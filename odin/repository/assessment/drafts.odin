package assessment

import "core:encoding/json"
import d "../../domain"
import "../classes"
import st "../store"

draft :: proc(s: ^st.Store, id: string) -> (map[string]string, string) {
	r, err := st.one(s, "SELECT answers FROM drafts WHERE attempt_id=?", id)
	if err != "" { return nil, err }
	out: map[string]string
	if json.unmarshal(transmute([]byte)st.str(r,"answers"), &out) != nil { return nil, "invalid draft" }
	return out, ""
}

@(private)
save_draft :: proc(s: ^st.Store, id: string, values: map[string]string) -> string {
	body, err := json.marshal(values)
	if err != nil { return "invalid draft" }
	return st.exec(s,"UPDATE drafts SET answers=?,updated_at=? WHERE attempt_id=?",string(body),st.now(),id)
}

// Shared creation path for single swimmers, multi-student assessments and
// timed heats. A timed heat needs a fresh draft for every participant.
@(private)
prepare :: proc(s: ^st.Store, person,lesson,key: string, timed: bool) -> (d.Multi_Attempt, string) {
	p, err := classes.check_lesson(s,person,lesson)
	if err != "" { return {}, err }
	if timed && !p.active { return {}, "this swimmer is no longer enrolled" }
	cat, problem := st.catalog_for(s,p.curriculum_version)
	if problem != "" { return {}, problem }
	if err = d.validate_new_attempt(cat,p.level,key,p.active); err != "" { return {}, err }
	r, found := st.one(s,`SELECT id FROM attempts WHERE enrollment_id=? AND lesson_id=?
		AND skill_id=? AND curriculum_version=? AND submitted_at IS NULL`,person,lesson,key,p.curriculum_version)
	out := d.Multi_Attempt{person_id=person,name=p.name}
	if found == "" {
		if timed { return {}, "this swimmer already has an unfinished attempt" }
		out.attempt_id = st.str(r,"id")
		out.original_answers,err = draft(s,out.attempt_id)
		return out,err
	}
	if found != st.NOT_FOUND { return {}, found }
	out.created = true
	out.attempt_id = st.id()
	out.original_answers = make(map[string]string)
	err = st.exec(s,"INSERT INTO attempts VALUES (?,?,?,?,?,?,NULL,0)",out.attempt_id,person,lesson,key,p.curriculum_version,st.now())
	if err != "" { return {}, err }
	return out,st.exec(s,"INSERT INTO drafts VALUES (?,?,?)",out.attempt_id,"{}",st.now())
}

new_attempt :: proc(s: ^st.Store,person,lesson,key: string) -> (string,string) {
	opened, err := open_multi_attempts(s,[]string{person},lesson,key)
	if err != "" { return "",err }
	return opened[0].attempt_id,""
}

open_multi_attempts :: proc(s: ^st.Store,people: []string,lesson,key: string) -> (out: []d.Multi_Attempt,err: string) {
	if len(people)==0 { return nil,"select at least one swimmer" }
	if err = st.begin(s); err != "" { return nil,err }
	defer if err != "" { st.rollback(s) }
	seen: map[string]bool
	out = make([]d.Multi_Attempt,len(people))
	for person,i in people {
		if seen[person] { return nil,"a swimmer was selected more than once" }
		seen[person] = true
		out[i],err = prepare(s,person,lesson,key,false)
		if err != "" { return nil,err }
	}
	if err = st.commit_local(s); err != "" { return nil,err }
	return out,""
}

replace_draft_answers :: proc(s: ^st.Store,id: string,values: map[string]string) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	a,e := st.get_attempt(s,id)
	if e != "" { return e }
	if a.submitted_at != nil { return st.NOT_FOUND }
	k,problem := st.skill(s,a.curriculum_version,a.skill_id)
	if problem != "" { return problem }
	clean := make(map[string]string,len(values))
	for sub,status in values {
		if err = d.validate_mark(k,sub,status); err != "" { return err }
		if status != "unmarked" { clean[sub] = status }
	}
	if _,err = draft(s,id); err != "" { return err }
	if err = save_draft(s,id,clean); err != "" { return err }
	return st.commit_local(s)
}

edit_attempt :: proc(s: ^st.Store,id: string) -> (err: string) {
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	if _,err = st.get_attempt(s,id); err != "" { return err }
	values,e := st.answers(s,id)
	if e != "" { return e }
	body,status := json.marshal(values)
	if status != nil { return "invalid saved answers" }
	if err = st.exec(s,"INSERT OR IGNORE INTO drafts VALUES (?,?,?)",id,string(body),st.now()); err != "" { return err }
	return st.commit_local(s)
}

mark :: proc(s: ^st.Store,id,sub,status: string) -> (err: string) {
	if status != "successful" && status != "not_yet" && status != "unmarked" { return "invalid subskill result" }
	if err = st.begin(s); err != "" { return err }
	defer if err != "" { st.rollback(s) }
	a,e := st.get_attempt(s,id)
	if e != "" { return e }
	k,problem := st.skill(s,a.curriculum_version,a.skill_id)
	if problem != "" { return problem }
	if err = d.validate_mark(k,sub,status); err != "" { return err }
	values,read_err := draft(s,id)
	if read_err != "" { return read_err }
	if status == "unmarked" { delete_key(&values,sub) } else { values[sub] = status }
	if err = save_draft(s,id,values); err != "" { return err }
	return st.commit_local(s)
}
