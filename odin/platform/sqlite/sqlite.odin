package sqlite

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"

// One owner per connection. Finish every statement before closing the DB.
// Errors preserve SQLite's numeric result codes, including unknown values.
DB :: distinct rawptr
Statement :: distinct rawptr
Error :: distinct i32
Value :: union { string, int, i64, f64, bool, []byte } // nil binds NULL

foreign import lib "system:sqlite3"
@(private)
foreign lib {
	sqlite3_open_v2 :: proc(path: cstring, db: ^DB, flags: i32, vfs: cstring) -> Error ---
	sqlite3_close :: proc(db: DB) -> Error ---
	sqlite3_errmsg :: proc(db: DB) -> cstring ---
	sqlite3_changes :: proc(db: DB) -> i32 ---
	sqlite3_last_insert_rowid :: proc(db: DB) -> i64 ---
	sqlite3_prepare_v2 :: proc(db: DB, sql: cstring, n: i32, stmt: ^Statement, tail: ^cstring) -> Error ---
	sqlite3_bind_parameter_count :: proc(stmt: Statement) -> i32 ---
	sqlite3_bind_int64 :: proc(stmt: Statement, i: i32, v: i64) -> Error ---
	sqlite3_bind_double :: proc(stmt: Statement, i: i32, v: f64) -> Error ---
	sqlite3_bind_null :: proc(stmt: Statement, i: i32) -> Error ---
	sqlite3_bind_text64 :: proc(stmt: Statement, i: i32, v: rawptr, n: u64, destroy: rawptr, encoding: u8) -> Error ---
	sqlite3_bind_blob64 :: proc(stmt: Statement, i: i32, v: rawptr, n: u64, destroy: rawptr) -> Error ---
	sqlite3_step :: proc(stmt: Statement) -> Error ---
	sqlite3_finalize :: proc(stmt: Statement) -> Error ---
	sqlite3_column_int64 :: proc(stmt: Statement, i: i32) -> i64 ---
	sqlite3_column_double :: proc(stmt: Statement, i: i32) -> f64 ---
	sqlite3_column_text :: proc(stmt: Statement, i: i32) -> [^]u8 ---
	sqlite3_column_blob :: proc(stmt: Statement, i: i32) -> [^]u8 ---
	sqlite3_column_bytes :: proc(stmt: Statement, i: i32) -> i32 ---
	sqlite3_column_type :: proc(stmt: Statement, i: i32) -> i32 ---
	sqlite3_column_count :: proc(stmt: Statement) -> i32 ---
	sqlite3_column_name :: proc(stmt: Statement, i: i32) -> cstring ---
}

@(private)
secure_files :: proc(path: string) -> bool {
	dir := os.dir(path)
	if dir != "" {
		err := os.make_directory_all(dir, {.Read_User, .Write_User, .Execute_User})
		if err != nil && err != .Exist { return false }
	}
	f, err := os.open(path, {.Create, .Read, .Write}, {.Read_User, .Write_User})
	if err != nil { return false }
	mode := posix.mode_t{.IRUSR, .IWUSR}
	status := posix.fchmod(posix.FD(os.fd(f)), mode)
	if os.close(f) != nil || status != .OK { return false }
	for suffix in ([]string{"-wal", "-shm"}) {
		side := fmt.caprintf("%s%s", path, suffix)
		defer delete(side)
		status = posix.chmod(side, mode)
		if status != .OK && posix.errno() != .ENOENT { return false }
	}
	return true
}

open :: proc(path: string) -> (DB, Error) {
	if path == "" || strings.contains(path, "\x00") || !secure_files(path) { return nil, 14 }
	// Prefix relative names so SQLite cannot interpret special names or URIs.
	name := fmt.caprintf("%s%s", "" if os.is_absolute_path(path) else "./", path)
	defer delete(name)
	db: DB
	err := sqlite3_open_v2(name, &db, 2, nil) // READWRITE, already created privately
	if err != 0 {
		if db != nil { sqlite3_close(db) }
		return nil, err
	}
	for sql in ([]string{"PRAGMA foreign_keys=ON", "PRAGMA synchronous=FULL", "PRAGMA busy_timeout=3000", "PRAGMA journal_mode=WAL"}) {
		if e := exec(db, sql); e != 0 {
			close(db)
			return nil, e
		}
	}
	return db, 0
}

close :: proc(db: DB) -> Error { return sqlite3_close(db) }
changes :: proc(db: DB) -> i32 { return sqlite3_changes(db) }
last_insert_id :: proc(db: DB) -> i64 { return sqlite3_last_insert_rowid(db) }
// Borrowed until the next SQLite call on this connection.
message :: proc(db: DB) -> string { return string(sqlite3_errmsg(db)) }

@(private)
bind_value :: proc(stmt: Statement, i: i32, value: Value) -> Error {
	// SQLITE_TRANSIENT copies before returning. Empty values require non-null pointers.
	copy_now := rawptr(max(uintptr))
	empty: u8
	switch v in value {
	case nil: return sqlite3_bind_null(stmt, i)
	case int: return sqlite3_bind_int64(stmt, i, i64(v))
	case i64: return sqlite3_bind_int64(stmt, i, v)
	case bool: return sqlite3_bind_int64(stmt, i, i64(v))
	case f64: return sqlite3_bind_double(stmt, i, v)
	case string:
		ptr := rawptr(raw_data(v)) if len(v) > 0 else rawptr(&empty)
		return sqlite3_bind_text64(stmt, i, ptr, u64(len(v)), copy_now, 1)
	case []byte:
		ptr := rawptr(raw_data(v)) if len(v) > 0 else rawptr(&empty)
		return sqlite3_bind_blob64(stmt, i, ptr, u64(len(v)), copy_now)
	}
	return 21
}

// Prepare exactly one statement. The caller owns the result and must finalize it.
query :: proc(db: DB, sql: string, args: ..Value) -> (Statement, Error) {
	if strings.contains(sql, "\x00") { return nil, 21 }
	src := strings.clone_to_cstring(sql)
	defer delete(src)
	stmt: Statement
	tail: cstring
	err := sqlite3_prepare_v2(db, src, -1, &stmt, &tail)
	if err != 0 { return nil, err }
	if stmt == nil { return nil, 21 }
	if strings.trim_space(string(tail)) != "" { err = 21 }
	if int(sqlite3_bind_parameter_count(stmt)) != len(args) { err = 25 }
	for value, idx in args {
		if err != 0 { break }
		err = bind_value(stmt, i32(idx+1), value)
	}
	if err != 0 {
		finalize(stmt)
		return nil, err
	}
	return stmt, 0
}

finalize :: proc(stmt: Statement) -> Error { return sqlite3_finalize(stmt) }
next :: proc(stmt: Statement) -> (bool, Error) {
	switch status := sqlite3_step(stmt); status {
	case 100: return true, 0
	case 101: return false, 0
	case: return false, status
	}
}

// Column indices start at zero. Text and blobs borrow the current row only.
// Copy before advancing, finalizing, or converting that column to another type.
integer :: proc(s: Statement, i: i32) -> i64 { return sqlite3_column_int64(s, i) }
real :: proc(s: Statement, i: i32) -> f64 { return sqlite3_column_double(s, i) }
is_null :: proc(s: Statement, i: i32) -> bool { return sqlite3_column_type(s, i) == 5 }
text :: proc(s: Statement, i: i32) -> string {
	p := sqlite3_column_text(s, i)
	return string(p[:sqlite3_column_bytes(s, i)])
}
blob :: proc(s: Statement, i: i32) -> []byte {
	p := sqlite3_column_blob(s, i)
	return p[:sqlite3_column_bytes(s, i)]
}

exec :: proc(db: DB, sql: string, args: ..Value) -> Error {
	stmt, err := query(db, sql, ..args)
	if err != 0 { return err }
	defer finalize(stmt)
	for {
		row, step_err := next(stmt)
		if !row { return step_err }
	}
}

transaction :: proc(db: DB, fn: proc(DB, rawptr) -> Error, data: rawptr = nil) -> Error {
	if e := exec(db, "BEGIN"); e != 0 { return e }
	err := fn(db, data)
	if err == 0 { err = exec(db, "COMMIT") }
	if err != 0 { exec(db, "ROLLBACK") }
	return err
}

// Column names are borrowed until reprepare or finalize.
column_name :: proc(s: Statement, i: i32) -> string { return string(sqlite3_column_name(s, i)) }
column_count :: proc(s: Statement) -> i32 { return sqlite3_column_count(s) }
column_type :: proc(s: Statement, i: i32) -> i32 { return sqlite3_column_type(s, i) }
