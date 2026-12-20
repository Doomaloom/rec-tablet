package feedback

import "core:slice"
import c "../../curriculum"
import d "../../domain"
import st "../store"
import "../assessment"

feedback :: proc(s: ^st.Store,person: string) -> ([]d.Feedback,string) {
	return by_completion(s,person,false)
}

completed_feedback :: proc(s: ^st.Store,person: string) -> ([]d.Feedback,string) {
	return by_completion(s,person,true)
}

Target :: struct { key,version: string }

@(private)
by_completion :: proc(s: ^st.Store,person: string,complete: bool) -> (out: []d.Feedback,err: string) {
	if err = st.exec(s,"BEGIN"); err != "" { return nil,err }
	defer if err != "" { st.rollback(s) }
	pairs,e := st.rows(s,`SELECT DISTINCT skill_id,curriculum_version FROM attempts
		WHERE enrollment_id=? AND submitted_at IS NOT NULL`,person)
	if e != "" { return nil,e }
	seen: map[Target]bool
	m := &s.bundle.migration
	for r in pairs {
		key,version := st.str(r,"skill_id"),st.str(r,"curriculum_version")
		if m.to == s.bundle.current.version && version == m.from {
			for current in c.new_skills(m,key) { seen[Target{current,m.to}] = true }
		} else {
			seen[Target{key,version}] = true
		}
	}
	targets: [dynamic]Target
	for target in seen { append(&targets,target) }
	slice.sort_by(targets[:],proc(a,b: Target) -> bool {
		return a.version < b.version if a.version != b.version else a.key < b.key
	})
	entries: [dynamic]d.Feedback
	for target in targets {
		p,problem := assessment.progress(s,person,target.key,target.version)
		if problem != "" { return nil,problem }
		if p.complete != complete { continue }
		entry,read_err := summarize(s,person,target,p)
		if read_err != "" { return nil,read_err }
		append(&entries,entry)
	}
	return entries[:],st.commit_local(s)
}

// Count misses across all submissions. Remaining criteria and timed metrics
// come only from the latest observation. Current-version marks win exact ties.
@(private)
summarize :: proc(s: ^st.Store,person: string,target: Target,p: d.Progress) -> (d.Feedback,string) {
	key,version := target.key,target.version
	k,err := st.skill(s,version,key)
	if err != "" { return {},err }
	old,e := st.translated_attempts(s,person,key,version)
	if e != "" { return {},e }
	latest,read_err := st.one(s,`SELECT a.id,l.date,a.created_at FROM attempts a JOIN lessons l ON l.id=a.lesson_id
		WHERE a.enrollment_id=? AND a.skill_id=? AND a.curriculum_version=? AND a.submitted_at IS NOT NULL
		ORDER BY l.date DESC,a.created_at DESC,a.rowid DESC LIMIT 1`,person,key,version)
	if read_err != "" && read_err != st.NOT_FOUND { return {},read_err }
	id,date,created := st.str(latest,"id"),st.str(latest,"date"),st.str(latest,"created_at")
	values: map[string]string
	if id != "" {
		values,err = st.answers(s,id)
		if err != "" { return {},err }
	}
	misses,problem := st.rows(s,`SELECT r.subskill_id,COUNT(*) missed FROM results r JOIN attempts a ON a.id=r.attempt_id
		WHERE a.enrollment_id=? AND a.skill_id=? AND a.curriculum_version=? AND a.submitted_at IS NOT NULL
		AND r.status='not_yet' GROUP BY r.subskill_id`,person,key,version)
	if problem != "" { return {},problem }
	counts: map[string]int
	for r in misses { counts[st.str(r,"subskill_id")] = st.num(r,"missed") }
	for t in old {
		if id=="" || t.date>date || (t.date==date && t.created_at>created) {
			id,date,created,values = t.source_id,t.date,t.created_at,t.results
		}
		for sub,status in t.results {
			if status=="not_yet" { counts[sub] += 1 }
		}
	}
	missed: [dynamic]d.Subskill_Miss
	for sub in k.subskills {
		if n := counts[sub.id]; n>0 { append(&missed,d.Subskill_Miss{sub,n}) }
	}
	entry := d.Feedback{skill=k^,version=version,progress=p,remaining=d.remaining(k,values),missed_subskills=missed[:]}
	timed,status := st.one(s,"SELECT * FROM timed_attempts WHERE attempt_id=?",id)
	if status == "" {
		entry.timed = true
		entry.timed_required = st.num(timed,"laps_required")
		entry.timed_laps = st.num(timed,"laps_completed")
		entry.timed_elapsed_ms = i64(st.num(timed,"elapsed_ms"))
	} else if status != st.NOT_FOUND { return {},status }
	return entry,""
}
