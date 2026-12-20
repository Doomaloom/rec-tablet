package repository_transfer

import "core:encoding/json"
import "core:fmt"
import "../../platform/files"
import wire "../../transfer"
import st "../store"

// The v1 export contract excludes local grant, queue and lesson-plan data.
// Omit the timed table unless an observation actually uses it.
snapshot :: proc(s: ^st.Store) -> (out: wire.Snapshot,err: string) {
	if err = st.exec(s,"BEGIN"); err!="" { return {},err }
	defer if err!="" { st.rollback(s) }
	out = {schema_version=1,kind="rec-tablet-results",exported_at=st.now(),database_version=1}
	for table in ([]string{"meta","curricula","courses","swimmers","enrollments","lessons","attendance",
		"attempts","results","drafts","revisions","timed_attempts"}) {
		rows,e := st.rows(s,fmt.aprintf("SELECT * FROM %s",table))
		if e!="" { return {},e }
		if table=="timed_attempts" && len(rows)==0 { continue }
		items := make([]json.Object,max(len(rows),1))[:len(rows)]
		for r,i in rows {
			for key,value in r {
				switch v in value {
				case nil: items[i][key] = json.Null(nil)
				case string: items[i][key] = v
				case i64: items[i][key] = v
				case int: items[i][key] = i64(v)
				case f64: items[i][key] = v
				case bool: items[i][key] = v
				case []byte: return {},"unexpected binary data in results"
				}
			}
		}
		out.tables[table] = items
	}
	return out,st.commit_local(s)
}

export_file :: proc(s: ^st.Store,path: string) -> string {
	for suffix in ([]string{"","-wal","-shm",".lock",".go.lock"}) {
		if files.same_path(path,fmt.aprintf("%s%s",s.path,suffix)) { return "choose a JSON file separate from the app database" }
	}
	snap,err := snapshot(s)
	if err!="" { return err }
	if status := files.write_json(path,snap); status!=nil { return fmt.aprintf("cannot write results: %v",status) }
	return ""
}
