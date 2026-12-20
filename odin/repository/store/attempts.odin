package store

import "core:encoding/json"
import "core:slice"
import c "../../curriculum"
import d "../../domain"

attempt_from :: proc(r: Record) -> d.Attempt {
	a := d.Attempt{
		id = str(r,"id"), enrollment_id = str(r,"enrollment_id"), lesson_id = str(r,"lesson_id"),
		skill_id = str(r,"skill_id"), curriculum_version = str(r,"curriculum_version"),
		created_at = str(r,"created_at"), date = str(r,"date"),
		success = num(r,"success") != 0, editing = num(r,"editing") != 0,
	}
	if r["submitted_at"] != nil {
		a.submitted_at = new(string)
		a.submitted_at^ = str(r,"submitted_at")
	}
	return a
}

get_attempt :: proc(s: ^Store, key: string) -> (d.Attempt,string) {
	r, err := one(s, "SELECT * FROM attempts WHERE id=?", key)
	return attempt_from(r), err
}

answers :: proc(s: ^Store, key: string) -> (map[string]string,string) {
	rs, err := rows(s, "SELECT subskill_id,status FROM results WHERE attempt_id=?", key)
	out := make(map[string]string,len(rs))
	for r in rs { out[str(r,"subskill_id")] = str(r,"status") }
	return out, err
}

same_marks :: proc(a,b: map[string]string) -> bool {
	for k,v in a { if v != "unmarked" && b[k] != v { return false } }
	for k,v in b { if v != "unmarked" && a[k] != v { return false } }
	return true
}

legacy_skills :: proc(s: ^Store, key, version: string) -> []string {
	m := &s.bundle.migration
	if version != m.to || version != s.bundle.current.version { return nil }
	return c.old_skills(m,key)
}

list_attempts :: proc(s: ^Store, person,key,version: string) -> ([]d.Attempt,string) {
	olds := legacy_skills(s,key,version)
	ids, _ := json.marshal(olds)
	rs, err := rows(s, `SELECT a.*,l.date,d.answers,d.attempt_id IS NOT NULL editing
		FROM attempts a JOIN lessons l ON l.id=a.lesson_id LEFT JOIN drafts d ON d.attempt_id=a.id
		WHERE a.enrollment_id=? AND ((a.skill_id=? AND a.curriculum_version=?) OR
		(a.curriculum_version=? AND a.skill_id IN (SELECT value FROM json_each(?))))
		ORDER BY a.created_at DESC,a.rowid DESC`, person,key,version,s.bundle.migration.from,string(ids))
	if err != "" { return nil,err }
	out := make([]d.Attempt,len(rs))
	for r,i in rs {
		a := attempt_from(r)
		if a.editing && a.submitted_at != nil {
			draft: map[string]string
			if json.unmarshal(transmute([]byte)str(r,"answers"), &draft) == nil {
				saved, e := answers(s,a.id)
				if e != "" { return nil,e }
				a.editing = !same_marks(draft,saved)
			}
		}
		out[i] = a
	}
	return out,""
}

Translated_Attempt :: struct {
	using translated: c.Translated,
	date, created_at, submitted_at: string,
}

// Translation is derived at read time. Saved results retain the source schema.
translated_attempts :: proc(s: ^Store, person,key,version: string) -> ([]Translated_Attempt,string) {
	olds := legacy_skills(s,key,version)
	if len(olds) == 0 { return nil,"" }
	target := c.skill(&s.bundle.current,key)
	if target == nil { return nil,"" }
	m := &s.bundle.migration
	rs, err := rows(s, `SELECT a.*,l.date FROM attempts a JOIN lessons l ON l.id=a.lesson_id
		WHERE a.enrollment_id=? AND a.curriculum_version=? AND a.submitted_at IS NOT NULL
		ORDER BY l.date DESC,a.created_at DESC,a.rowid DESC`,person,m.from)
	if err != "" { return nil,err }
	out: [dynamic]Translated_Attempt
	for r in rs {
		a := attempt_from(r)
		if !slice.contains(olds,a.skill_id) { continue }
		marks,e := answers(s,a.id)
		if e != "" { return nil,e }
		if value,ok := c.translate_to(m,target,{a.id,a.skill_id,a.success,marks}); ok {
			append(&out,Translated_Attempt{value,a.date,a.created_at,a.submitted_at^})
		}
	}
	return out[:],""
}
