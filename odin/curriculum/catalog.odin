package curriculum

import "core:encoding/json"
import "core:strings"
import "core:unicode"
import "core:slice"

ASSETS :: "../../src/workflows/swimming/curriculum/"
CURRENT_JSON :: #load(ASSETS+"catalog.json")
PREVIOUS_JSON :: #load(ASSETS+"catalog-templates-b50c7f987e101b7e.json")
MIGRATION_JSON :: #load(ASSETS+"catalog-migration.json")

Catalog :: struct {
	schema_version: int `json:"schemaVersion"`,
	program_id: string `json:"programId"`,
	version: string,
	levels: []Level,
	by_level: map[string]^Level `json:"-"`,
	by_skill: map[string]^Skill `json:"-"`,
	normalized: map[string]string `json:"-"`,
}
Level :: struct {
	id, name, source: string,
	source_sha256: string `json:"sourceSha256"`,
	skills: []Skill,
	kind: string,
	references: []string `json:"references,omitempty"`,
	unmapped_subskills: []Subskill `json:"unmappedSubskills,omitempty"`,
}
Skill :: struct {
	id, number, name: string,
	source_skill_id: string `json:"sourceSkillId"`,
	source_name: string `json:"sourceName"`,
	source_lines: []string `json:"sourceLines"`,
	subskills: []Subskill,
}
Subskill :: struct {
	id, text: string,
	group: []string,
}
Bundle :: struct {
	current, previous: Catalog,
	migration: Migration,
	titles: map[string]string,
	aliases: map[string][]string,
}

// Initialize once in a caller-owned arena. Catalog pointers and strings are
// borrowed until the arena is released. Discard the arena on parse failure.
init :: proc(b: ^Bundle, allocator := context.allocator) -> bool {
	context.allocator = allocator
	if !parse_catalog(&b.current, CURRENT_JSON) || !parse_catalog(&b.previous, PREVIOUS_JSON) ||
	   !parse_migration(&b.migration, MIGRATION_JSON) { return false }
	return b.migration.from == b.previous.version && b.migration.to == b.current.version &&
	       json.unmarshal(#load(ASSETS+"compact_titles.json"), &b.titles) == nil &&
	       json.unmarshal(#load(ASSETS+"planned_skill_ids.json"), &b.aliases) == nil
}

parse_catalog :: proc(c: ^Catalog, data: []byte) -> bool {
	if json.unmarshal(data,c) != nil || c.version == "" || len(c.levels)==0 { return false }
	for &l in c.levels {
		if l.id == "" || l.id in c.by_level { return false }
		c.by_level[l.id] = &l
		for label in ([2]string{l.id,l.name}) {
			key := normalized(label)
			if key not_in c.normalized { c.normalized[key] = l.id }
		}
		for &s in l.skills {
			if s.id == "" || s.id in c.by_skill { return false }
			c.by_skill[s.id] = &s
		}
	}
	return true
}

normalized :: proc(value: string) -> string {
	buf := strings.builder_make(0,len(value))
	for r in value {
		if unicode.is_letter(r) || unicode.is_number(r) { strings.write_rune(&buf,unicode.to_lower(r)) }
	}
	return strings.to_string(buf)
}

normalize_level :: proc(c: ^Catalog, value: string) -> string {
	key := normalized(value)
	defer delete(key)
	if id,ok := c.normalized[key]; ok { return id }
	return value
}

catalog_for :: proc(b: ^Bundle, version: string) -> ^Catalog {
	if version == b.current.version { return &b.current }
	if version == b.previous.version { return &b.previous }
	return nil
}

level :: proc(c: ^Catalog, id: string) -> ^Level {
	if c == nil { return nil }
	return c.by_level[id]
}

skill :: proc(c: ^Catalog, id: string) -> ^Skill {
	if c == nil { return nil }
	return c.by_skill[id]
}

compact_title :: proc(b: ^Bundle, s: ^Skill) -> string {
	if title := b.titles[s.id]; title != "" { return title }
	return s.name
}

// Caller owns the returned slice. Nested fields borrow catalog data.
planned_skills :: proc(b: ^Bundle, l: ^Level, id: string) -> []Skill {
	if aliases,explicit := b.aliases[id]; explicit {
		out := make([]Skill,len(aliases))
		n := 0
		for alias in aliases {
			for s in l.skills {
				if s.id == alias { out[n] = s; n += 1; break }
			}
		}
		return out[:n]
	}
	ids := new_skills(&b.migration,id)
	out := make([]Skill,max(1,len(ids)))
	n := 0
	for s in l.skills {
		if slice.contains(ids,s.id) { out[n] = s; n += 1 }
	}
	if n == 0 {
		for s in l.skills {
			if s.id == id { out[0] = s; n = 1; break }
		}
	}
	return out[:n]
}
