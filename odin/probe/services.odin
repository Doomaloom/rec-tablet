package main

import "core:fmt"

foreign import sqlite "system:sqlite3"
foreign sqlite {
	sqlite3_open :: proc(name: cstring, db: ^rawptr) -> i32 ---
	sqlite3_exec :: proc(db: rawptr, sql: cstring, callback, data, err: rawptr) -> i32 ---
	sqlite3_changes :: proc(db: rawptr) -> i32 ---
	sqlite3_close :: proc(db: rawptr) -> i32 ---
	sqlite3_libversion :: proc() -> cstring ---
}
foreign import curl "system:curl"
foreign curl {
	curl_version :: proc() -> cstring ---
}

check_services :: proc() -> bool {
	db: rawptr
	status := sqlite3_open(":memory:", &db)
	if db == nil { return false }
	defer sqlite3_close(db)
	if status != 0 { return false }
	sql :: "CREATE TABLE probe(value TEXT); INSERT INTO probe VALUES ('Rubik');"
	if sqlite3_exec(db, sql, nil, nil, nil) != 0 || sqlite3_changes(db) != 1 { return false }
	fmt.println("SQLite", sqlite3_libversion(), curl_version())
	return true
}
