package sqlite

import "core:fmt"
import "core:os"
import "core:testing"

@(test)
policy_and_queries :: proc(t: ^testing.T) {
	dir, err := os.make_directory_temp("", "sqlite", context.allocator)
	if !testing.expect(t, err == nil) { return }
	defer delete(dir)
	defer os.remove_all(dir)
	path := fmt.aprintf("%s/private/db?#", dir)
	defer delete(path)
	db, status := open(path)
	if !testing.expect(t, status == 0) { return }
	if !testing.expect(t, close(db) == 0) { return }
	db, status = open(path)
	if !testing.expect(t, status == 0) { return }
	defer testing.expect(t, close(db) == 0)
	expected := []string{"wal", "1", "2", "3000"}
	pragmas := []string{"journal_mode", "foreign_keys", "synchronous", "busy_timeout"}
	for pragma, i in pragmas {
		sql := fmt.aprintf("PRAGMA %s", pragma)
		defer delete(sql)
		s, e := query(db, sql)
		if !testing.expect(t, e == 0) { return }
		defer finalize(s)
		row, step := next(s)
		testing.expect(t, row && step == 0 && text(s, 0) == expected[i])
	}
	testing.expect(t, exec(db, "CREATE TABLE sample(x TEXT)") == 0)
	for suffix in ([]string{"", "-shm", "-wal"}) {
		name := fmt.aprintf("%s%s", path, suffix)
		defer delete(name)
		info, stat_err := os.stat(name, context.allocator)
		if !testing.expect(t, stat_err == nil) { return }
		defer os.file_info_delete(info, context.allocator)
		testing.expect(t, info.mode == {.Read_User, .Write_User})
	}
	insert :: proc(db: DB, abort: rawptr) -> Error {
		if e := exec(db, "INSERT INTO sample VALUES (?)", "a'\x00b"); e != 0 { return e }
		return 1 if abort != nil else 0
	}
	testing.expect(t, transaction(db, insert, &db) == 1)
	testing.expect(t, transaction(db, insert) == 0)
	testing.expect(t, exec(db, "SELECT ?") != 0)
	testing.expect(t, exec(db, "SELECT 1; SELECT 2") != 0)
	s, e := query(db, "SELECT x, ?, ?, ?, ?, ?, ? FROM sample", 42, nil, "", []byte{1,2}, 1.5, true)
	if !testing.expect(t, e == 0) { return }
	defer finalize(s)
	row, step := next(s)
	if !testing.expect(t, row && step == 0) { return }
	testing.expect(t, text(s, 0) == "a'\x00b" && integer(s, 1) == 42)
	testing.expect(t, is_null(s, 2) && !is_null(s, 3))
	testing.expect(t, string(blob(s, 4)) == "\x01\x02" && real(s, 5) == 1.5 && integer(s, 6) == 1)
	row, step = next(s)
	testing.expect(t, !row && step == 0)
}
