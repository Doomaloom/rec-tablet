package domain

import c "../curriculum"

Course :: struct {id, name, level, time, location, lesson_id, curriculum_version: string}
Enrollment :: struct {
	id, name, level, course_id, curriculum_version: string,
	active: bool,
}
Attempt :: struct {
	id, enrollment_id, lesson_id, skill_id, curriculum_version, created_at, date: string,
	submitted_at: ^string,
	success, editing: bool,
}
Multi_Attempt :: struct {
	attempt_id, person_id, name: string,
	original_answers: map[string]string,
	created: bool,
}
Progress :: struct {
	assessed, successes: int,
	complete: bool,
}
Subskill_Miss :: struct {
	subskill: c.Subskill,
	count: int,
}
Feedback :: struct {
	skill: c.Skill,
	version: string,
	using progress: Progress,
	missed_subskills: []Subskill_Miss,
	remaining: []c.Subskill,
	timed: bool,
	timed_elapsed_ms: i64,
	timed_laps, timed_required: int,
}
Timed_Participant :: struct {
	attempt_id, enrollment_id, person_id, name: string,
	laps_required, laps_completed: int,
	elapsed_ms: i64,
}
Timed_Result :: struct {
	attempt_id: string,
	laps_required, laps_completed: int,
	elapsed_ms: i64,
	success: bool,
}

REQUIRED_SUCCESSES :: 3
INCOMPLETE :: "assess every subskill before submitting this attempt"

calculate_progress :: proc(assessed, successes: int) -> Progress {
	return {assessed,successes,successes >= REQUIRED_SUCCESSES}
}

assess :: proc(s: ^c.Skill, answers: map[string]string) -> (bool,string) {
	if s == nil || len(answers) != len(s.subskills) { return false, INCOMPLETE }
	success := true
	for sub in s.subskills {
		switch answers[sub.id] {
		case "successful":
		case "not_yet": success = false
		case: return false, INCOMPLETE
		}
	}
	return success, ""
}

// Caller owns the slice. Each criterion borrows its catalog strings and groups.
remaining :: proc(s: ^c.Skill, answers: map[string]string) -> []c.Subskill {
	n := 0
	for sub in s.subskills { if answers[sub.id] == "not_yet" { n += 1 } }
	out := make([]c.Subskill,n)
	i := 0
	for sub in s.subskills {
		if answers[sub.id] == "not_yet" { out[i] = sub; i += 1 }
	}
	return out
}

validate_mark :: proc(s: ^c.Skill, id, status: string) -> string {
	if status != "successful" && status != "not_yet" && status != "unmarked" {
		return "invalid subskill result"
	}
	if s != nil {
		for sub in s.subskills { if sub.id == id { return "" } }
	}
	return "unknown subskill for this attempt"
}

validate_new_attempt :: proc(catalog: ^c.Catalog, level_id, skill_id: string, active: bool) -> string {
	if l := c.level(catalog,level_id); l != nil {
		for s in l.skills {
			if s.id != skill_id { continue }
			if !active { return "this swimmer is no longer enrolled; existing results remain available" }
			return ""
		}
	}
	return "this skill is not part of the swimmer's assigned level"
}
