package repository_sync

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:time"
import c "../../curriculum"
import "../../platform/curl"
import wire "../../transfer"
import st "../store"
import repo "../transfer"

Read_Response :: struct {
	schema_version: wire.JSON_Integer `json:"schemaVersion"`,
	records: []Record,
	conflicts: []struct {
		operation: struct { operation_id: string `json:"operationId"` },
		resolved: bool,
	},
}

Record :: struct {
	session_id: string `json:"sessionId"`,
	dataset_id: string `json:"datasetId"`,
	class_id: string `json:"classId"`,
	enrollment_id: string `json:"enrollmentId"`,
	record_id: string `json:"recordId"`,
	kind,action: string,
	lesson_date: string `json:"lessonDate"`,
	version: string `json:"curriculumVersion"`,
	payload: wire.Raw_JSON,
	revision: wire.JSON_Integer,
	deleted,success: bool,
}

Attempt_Payload :: struct {
	skill_id: string `json:"skillId"`,
	created_at: string `json:"createdAt"`,
	submitted_at: string `json:"submittedAt"`,
	results: []struct {
		subskill_id: string `json:"subskillId"`,
		status: string,
	},
	timed: wire.Raw_JSON,
}

Timed :: struct {
	required: wire.JSON_Integer `json:"lapsRequired"`,
	completed: wire.JSON_Integer `json:"lapsCompleted"`,
	elapsed: wire.JSON_Integer `json:"elapsedMs"`,
}

// The read capability is borrowed only for this redemption. A pull commits
// directly after normalizing clean records so server edits do not echo.
read_accepted :: proc(s: ^st.Store,credentials: ^wire.SyncCredentials,cancel: ^bool=nil,perform: Transport=curl.perform) -> (err: string) {
	if credentials==nil { return "" }
	response: Read_Response
	err = request(perform,{server=credentials.server,endpoint=.Read,token=credentials.read_token,cancel=cancel},&response)
	if err!="" { return err }
	if response.schema_version!=1 { return "unsupported results schema" }
	if err = st.begin(s); err!="" { return err }
	defer if err!="" { st.rollback(s) }
	g,e := repo.grant(s)
	if e!="" { return e }
	if g.session_id!=credentials.session_id || g.dataset_id!=credentials.dataset_id || g.instructor_id!=credentials.instructor_id {
		return "invalid result scope"
	}
	for conflict in response.conflicts {
		if conflict.resolved {
			err = st.exec(s,"DELETE FROM sync_review WHERE operation_id=?",conflict.operation.operation_id)
			if err!="" { return err }
		}
	}
	// Keep response and transaction alive for the entire pull. A record's
	// queries, decoded payload and any historical catalog can expire together.
	outer := context.allocator
	scratch: virtual.Arena
	if virtual.arena_init_growing(&scratch,1<<18)!=nil { return "cannot allocate refresh memory" }
	defer virtual.arena_destroy(&scratch)
	for record in response.records {
		context.allocator = virtual.arena_allocator(&scratch)
		context.temp_allocator = context.allocator
		defer virtual.arena_free_all(&scratch)
		if err = apply_record(s,credentials,record); err!="" { return strings.clone(err,outer) }
	}
	if err = st.normalize_clean(s); err!="" { return err }
	return st.exec(s,"COMMIT")
}

@(private)
apply_record :: proc(s: ^st.Store,credentials: ^wire.SyncCredentials,r: Record) -> string {
	if r.session_id!=credentials.session_id || r.dataset_id!=credentials.dataset_id ||
	   r.revision<1 || r.record_id=="" || wire.date(r.lesson_date)!="" ||
	   (r.action!="upsert" && r.action!="delete") { return "invalid result scope" }
	m,err := st.one(s,`SELECT m.local_id,e.course_id FROM sync_mapping m JOIN enrollments e ON e.id=m.local_id
		WHERE m.remote_id=? AND m.class_id=?`,r.enrollment_id,r.class_id)
	if err!="" { return "result identity outside local roster" }
	l,e := st.one(s,"SELECT id FROM lessons WHERE course_id=? AND date=?",st.str(m,"course_id"),r.lesson_date)
	if e!="" { return "result lesson outside local roster" }
	guard,problem := st.one(s,`SELECT EXISTS(SELECT 1 FROM sync_state WHERE record_id=?1 AND revision>?2)
		OR EXISTS(SELECT 1 FROM sync_outbox WHERE record_id=?1) AS skip`,r.record_id,int(r.revision))
	if problem!="" { return problem }
	if st.num(guard,"skip")!=0 { return "" }
	catalog,catalog_err := st.catalog_for(s,r.version)
	if r.version=="" || catalog_err!="" { return "result curriculum unavailable" }
	person,lesson := st.str(m,"local_id"),st.str(l,"id")
	deleted := r.deleted || r.action=="delete"
	switch r.kind {
	case "attendance":
		if r.record_id!=fmt.aprintf("attendance:%s:%s",r.enrollment_id,r.lesson_date) { return "invalid attendance identity" }
		if deleted {
			err = st.exec(s,"DELETE FROM attendance WHERE lesson_id=? AND enrollment_id=?",lesson,person)
		} else {
			p: struct { status: string }
			if json.unmarshal(transmute([]byte)r.payload,&p)!=nil ||
			   (p.status!="present" && p.status!="absent" && p.status!="unmarked") { return "invalid attendance" }
			err = st.exec(s,"INSERT OR REPLACE INTO attendance VALUES(?,?,?,?)",lesson,person,p.status,st.now())
		}
	case "attempt":
		a,status := st.get_attempt(s,r.record_id)
		if status!="" && status!=st.NOT_FOUND { return status }
		if status=="" && (a.enrollment_id!=person || a.lesson_id!=lesson) { return "attempt identity changed" }
		_,draft_err := st.one(s,"SELECT 1 FROM drafts WHERE attempt_id=?",r.record_id)
		if draft_err=="" { return "" }
		if draft_err!=st.NOT_FOUND { return draft_err }
		if deleted {
			for sql in ([]string{"DELETE FROM results WHERE attempt_id=?","DELETE FROM revisions WHERE attempt_id=?",
				"DELETE FROM timed_attempts WHERE attempt_id=?","DELETE FROM attempts WHERE id=?"}) {
				if err = st.exec(s,sql,r.record_id); err!="" { return err }
			}
		} else {
			err = upsert_attempt(s,r,catalog,person,lesson)
		}
	case: return "invalid result kind"
	}
	if err!="" { return err }
	// Clean upserts are regenerated from the database by normalize_clean.
	// Retain the canonical identity even when the source row was deleted.
	return st.exec(s,`INSERT INTO sync_state VALUES(?1,
		json_object('operationId','','sessionId',?2,'datasetId',?3,'classId',?4,'enrollmentId',?5,
		'recordId',?1,'kind',?6,'action',?7,'baseRevision',0,'lessonDate',?8,
		'curriculumVersion',?9,'payload',json('{}')),?10)
		ON CONFLICT(record_id) DO UPDATE SET body=excluded.body,revision=excluded.revision`,
		r.record_id,r.session_id,r.dataset_id,r.class_id,r.enrollment_id,r.kind,
		string("delete") if deleted else r.action,r.lesson_date,r.version,int(r.revision))
}

@(private)
upsert_attempt :: proc(s: ^st.Store,r: Record,catalog: ^c.Catalog,person,lesson: string) -> string {
	p: Attempt_Payload
	if json.unmarshal(transmute([]byte)r.payload,&p)!=nil { return "invalid attempt payload" }
	for stamp in ([]string{p.created_at,p.submitted_at}) {
		if !valid_timestamp(stamp) { return "invalid attempt time" }
	}
	skill := c.skill(catalog,p.skill_id)
	if skill==nil { return "unknown skill" }
	valid: map[string]bool
	for sub in skill.subskills { valid[sub.id] = true }
	for mark in p.results {
		if !valid[mark.subskill_id] || (mark.status!="successful" && mark.status!="not_yet") {
			return "invalid submitted criterion"
		}
		delete_key(&valid,mark.subskill_id)
	}
	if len(valid)>0 { return "incomplete submitted criteria" }
	err := st.exec(s,`INSERT INTO attempts VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
		skill_id=excluded.skill_id,curriculum_version=excluded.curriculum_version,created_at=excluded.created_at,
		submitted_at=excluded.submitted_at,success=excluded.success`,
		r.record_id,person,lesson,p.skill_id,r.version,p.created_at,p.submitted_at,r.success)
	if err!="" { return err }
	if err = st.exec(s,"DELETE FROM results WHERE attempt_id=?",r.record_id); err!="" { return err }
	for mark in p.results {
		if err = st.exec(s,"INSERT INTO results VALUES(?,?,?)",r.record_id,mark.subskill_id,mark.status); err!="" { return err }
	}
	if err = st.exec(s,"DELETE FROM timed_attempts WHERE attempt_id=?",r.record_id); err!="" { return err }
	if p.timed!="" && p.timed!="null" {
		v: Timed
		if json.unmarshal(transmute([]byte)p.timed,&v,.JSON,flags={.Disallow_Integer_Wrap})!=nil ||
		   v.required<1 || v.completed<0 || v.elapsed<0 { return "invalid timed result" }
		return st.exec(s,"INSERT INTO timed_attempts VALUES(?,?,?,?)",r.record_id,int(v.required),int(v.completed),int(v.elapsed))
	}
	return ""
}

// The SDK parser accepts exactly two fractional digits. Validate the variable
// precision used by Go and SQLite separately and retain the original string.
@(private)
valid_timestamp :: proc(stamp: string) -> bool {
	if len(stamp)<20 || stamp[10]!='T' { return false }
	i := 19
	if stamp[i]=='.' || stamp[i]==',' {
		i += 1
		for i<len(stamp) && stamp[i]>='0' && stamp[i]<='9' { i += 1 }
		if i==20 { return false }
	}
	zone := stamp[i:]
	if zone!="Z" && (len(zone)!=6 || (zone[0]!='+' && zone[0]!='-') || zone[1:3]>"24" || zone[4:]>"60") { return false }
	whole := fmt.aprintf("%s%s",stamp[:19],zone)
	_,_,leap,n := time.rfc3339_to_components(whole)
	return n==len(whole) && !leap
}
