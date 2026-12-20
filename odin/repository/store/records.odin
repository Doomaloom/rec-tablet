package store

import "core:strings"
import "core:slice"
import "../../platform/sqlite"

NOT_FOUND :: "this record is no longer available; return to My Classes"
Record :: map[string]sqlite.Value

str :: proc(r: Record, key: string) -> string {
	v, _ := r[key].(string)
	return v
}

num :: proc(r: Record, key: string) -> int {
	v, _ := r[key].(i64)
	return int(v)
}

exec :: proc(s: ^Store, sql: string, args: ..sqlite.Value) -> string {
	if sqlite.exec(s.db, sql, ..args) != 0 { return strings.clone(sqlite.message(s.db)) }
	return ""
}

// Use a caller-owned operation arena for context.allocator. All results including
// column names and values survive statement finalization until that arena resets.
rows :: proc(s: ^Store, sql: string, args: ..sqlite.Value) -> ([]Record, string) {
	q, e := sqlite.query(s.db, sql, ..args)
	if e != 0 { return nil, strings.clone(sqlite.message(s.db)) }
	defer sqlite.finalize(q)
	out: [dynamic]Record
	keys := make([]string, sqlite.column_count(q))
	for {
		ok, status := sqlite.next(q)
		if status != 0 { return nil, strings.clone(sqlite.message(s.db)) }
		if !ok { break }
		r := make(Record, len(keys))
		for &key, i in keys {
			col := i32(i)
			if len(out) == 0 { key = strings.clone(sqlite.column_name(q, col)) }
			switch sqlite.column_type(q, col) {
			case 1: r[key] = sqlite.integer(q, col)
			case 2: r[key] = sqlite.real(q, col)
			case 3: r[key] = strings.clone(sqlite.text(q, col))
			case 4: r[key] = slice.clone(sqlite.blob(q, col))
			case 5: r[key] = nil
			}
		}
		append(&out, r)
	}
	return out[:], ""
}

one :: proc(s: ^Store, sql: string, args: ..sqlite.Value) -> (Record, string) {
	rs, err := rows(s, sql, ..args)
	if err != "" { return nil, err }
	if len(rs) == 0 { return nil, NOT_FOUND }
	return rs[0], ""
}
