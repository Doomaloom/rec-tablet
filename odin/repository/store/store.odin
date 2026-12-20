package store

import "core:encoding/uuid"
import "core:encoding/json"
import "core:crypto"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "../../platform/sqlite"
import c "../../curriculum"

Store :: struct {
	db: sqlite.DB,
	path: string,
	bundle: ^c.Bundle,
}

id :: proc() -> string {
	context.random_generator = crypto.random_generator()
	return uuid.to_string_allocated(uuid.generate_v4())
}

now :: proc() -> string {
	t := time.now()
	date, _ := time.time_to_rfc3339(t, 0, false)
	return fmt.aprintf("%s.%06d+00:00", date[:19], time.time_to_unix_nano(t)/1000%1000000)
}

begin :: proc(s: ^Store) -> string { return exec(s, "BEGIN IMMEDIATE") }
rollback :: proc(s: ^Store) { sqlite.exec(s.db, "ROLLBACK") }

commit :: proc(s: ^Store) -> string {
	if err := capture_sync(s); err != "" { rollback(s); return err }
	return commit_local(s)
}

// Use for reads, drafts, or changes whose outbound operation is already staged.
// SQLite still performs its normal synchronous FULL commit.
commit_local :: proc(s: ^Store) -> string {
	err := exec(s, "COMMIT")
	if err != "" { rollback(s) }
	return err
}

// The bundle and the allocation arena for path must live until close.
open :: proc(path: string, bundle: ^c.Bundle) -> (Store, string) {
	if bundle == nil { return {}, "missing curriculum" }
	return open_with_catalog(path, bundle, &bundle.current)
}

open_with_catalog :: proc(path: string, bundle: ^c.Bundle, catalog: ^c.Catalog) -> (Store, string) {
	if bundle == nil || catalog == nil || catalog.version == "" { return {}, "missing curriculum" }
	bundle := bundle
	if catalog != &bundle.current {
		copy := new(c.Bundle)
		copy^ = bundle^
		copy.current = catalog^
		bundle = copy
	}
	db, status := sqlite.open(path)
	if status != 0 { return {}, "cannot open lesson database" }
	absolute, err := os.get_absolute_path(path, context.allocator)
	if err != nil { sqlite.close(db); return {}, "cannot resolve lesson database path" }
	s := Store{db, absolute, bundle}
	if problem := initialize(&s); problem != "" {
		rollback(&s)
		sqlite.close(db)
		return {}, problem
	}
	return s, ""
}

close :: proc(s: ^Store) -> string {
	if sqlite.close(s.db) != 0 { return "lesson database still in use" }
	s.db = nil
	return ""
}

// Only used for the embedded DDL, which has no semicolons in strings or triggers.
schema :: proc(s: ^Store, ddl: string) -> string {
	for stmt in strings.split(ddl, ";") {
		if strings.trim_space(stmt) == "" { continue }
		if err := exec(s, stmt); err != "" { return err }
	}
	return ""
}

initialize :: proc(s: ^Store) -> string {
	if err := begin(s); err != "" { return err }
	r, err := one(s, "PRAGMA user_version")
	if err != "" { return err }
	version := num(r, "user_version")
	if version > 2 { return "this database was created by a newer app; open it with that version" }
	if version == 0 {
		if err = schema(s, #load("../../../src/workflows/swimming/repository/schema.sql", string)); err != "" { return err }
	} else {
		if err = exec(s, `CREATE TABLE IF NOT EXISTS timed_attempts (
		 attempt_id TEXT PRIMARY KEY REFERENCES attempts(id),
		 laps_required INTEGER NOT NULL CHECK(laps_required > 0),
		 laps_completed INTEGER NOT NULL DEFAULT 0 CHECK(laps_completed >= 0),
		 elapsed_ms INTEGER NOT NULL DEFAULT 0 CHECK(elapsed_ms >= 0))`); err != "" { return err }
	}
	if err = exec(s, "CREATE TABLE IF NOT EXISTS lesson_plans (lesson_id TEXT PRIMARY KEY REFERENCES lessons(id), body TEXT NOT NULL)"); err != "" { return err }
	scope, e := one(s, "SELECT COUNT(*) n FROM sqlite_master WHERE type='table' AND name='sync_scope'")
	if e != "" { return e }
	if err = schema(s, #load("sync.sql", string)); err != "" { return err }
	if num(scope, "n") == 0 {
		if err = exec(s, "INSERT OR IGNORE INTO sync_scope SELECT DISTINCT e.course_id FROM enrollments e JOIN sync_mapping m ON m.local_id=e.id"); err != "" { return err }
	}
	current := s.bundle.current.version
	body, encoding_err := json.marshal(s.bundle.current)
	if encoding_err != nil { return "invalid curriculum" }
	if err = exec(s, "INSERT INTO curricula VALUES (?,?) ON CONFLICT(version) DO UPDATE SET body=excluded.body", current, string(body)); err != "" { return err }
	if err = exec(s, "INSERT OR IGNORE INTO curricula VALUES (?,?)", s.bundle.previous.version, string(c.PREVIOUS_JSON)); err != "" { return err }
	if err = exec(s, "UPDATE courses SET curriculum_version=? WHERE curriculum_version<>?", current, current); err != "" { return err }
	return commit(s)
}

meta :: proc(s: ^Store, key: string) -> (string, string) {
	r, err := one(s, "SELECT value FROM meta WHERE key=?", key)
	if err == NOT_FOUND { return "", "" }
	return str(r, "value"), err
}

catalog_for :: proc(s: ^Store, version: string) -> (^c.Catalog, string) {
	if cat := c.catalog_for(s.bundle, version); cat != nil { return cat, "" }
	r, err := one(s, "SELECT body FROM curricula WHERE version=?", version)
	if err != "" { return nil, err }
	cat := new(c.Catalog)
	if !c.parse_catalog(cat, transmute([]byte)str(r, "body")) { return nil, "invalid stored curriculum" }
	return cat, ""
}

skill :: proc(s: ^Store, version, key: string) -> (^c.Skill, string) {
	cat, err := catalog_for(s, version)
	if err != "" { return nil, err }
	v := c.skill(cat, key)
	if v == nil { return nil, "unknown skill" }
	return v, ""
}
