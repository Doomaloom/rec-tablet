package curriculum

import "core:encoding/json"
import "core:slice"

Migration :: struct {
	from, to: string,
	skills: map[string][]string,
	subskills: map[string]Subskill_Origin,
	inverse: map[string][dynamic]string `json:"-"`,
}
Subskill_Origin :: struct {
	from: []string,
	from_skill_success: bool `json:"fromSkillSuccess"`,
}
Old_Attempt :: struct {
	id, skill_id: string,
	success: bool,
	results: map[string]string,
}
Translated :: struct {
	source_id, skill_id: string,
	success: bool,
	results: map[string]string,
}

is_timed_skill :: proc(id: string) -> bool {
	return id == "Splash7:10" || id == "Splash8:9" || id == "Splash9:11"
}

parse_migration :: proc(m: ^Migration, data: []byte) -> bool {
	if json.unmarshal(data,m) != nil { return false }
	for id, olds in m.skills {
		for old in olds {
			if old not_in m.inverse { m.inverse[old] = {} }
			append(&m.inverse[old],id)
		}
	}
	for _, ids in m.inverse { slice.sort(ids[:]) }
	return true
}

// Both lists borrow immutable migration storage.
new_skills :: proc(m: ^Migration, id: string) -> []string { return m.inverse[id][:] }
old_skills :: proc(m: ^Migration, id: string) -> []string { return m.skills[id] }

criterion_success :: proc(origin: Subskill_Origin, a: Old_Attempt) -> bool {
	if len(origin.from) == 0 { return origin.from_skill_success && a.success }
	seen := false
	for id in origin.from {
		if result,ok := a.results[id]; ok {
			if result != "successful" { return false }
			seen = true
		}
	}
	return seen
}

// Read-only projection. Caller owns result maps and the translation slice.
translate_to :: proc(m: ^Migration, s: ^Skill, a: Old_Attempt) -> (Translated,bool) {
	if s == nil || !slice.contains(old_skills(m,s.id),a.skill_id) { return {}, false }
	t := Translated{source_id=a.id, skill_id=s.id, success=len(s.subskills)>0 && (!is_timed_skill(s.id) || a.success)}
	for sub in s.subskills {
		passed := criterion_success(m.subskills[sub.id],a)
		t.results[sub.id] = passed ? "successful" : "not_yet"
		t.success = t.success && passed
	}
	return t,true
}

translate :: proc(m: ^Migration, c: ^Catalog, a: Old_Attempt) -> []Translated {
	ids := new_skills(m,a.skill_id)
	out := make([]Translated,len(ids))
	n := 0
	for id in ids {
		if t,ok := translate_to(m,skill(c,id),a); ok { out[n] = t; n += 1 }
	}
	return out[:n]
}
