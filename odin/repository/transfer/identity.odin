package repository_transfer

import "core:encoding/json"
import wire "../../transfer"
import st "../store"

// Read tokens are intentionally absent from the persisted grant.
Upload_Grant :: struct {
	server: string `json:"Server"`,
	upload_token: string `json:"UploadToken"`,
	session_id: string `json:"SessionID"`,
	dataset_id: string `json:"DatasetID"`,
	instructor_id: string `json:"InstructorID"`,
	expires_at: string `json:"ExpiresAt"`,
}

grant :: proc(s: ^st.Store) -> (Upload_Grant,string) {
	r,err := st.one(s,"SELECT body FROM sync_config WHERE id=1")
	if err!="" { return {},err }
	g: Upload_Grant
	if json.unmarshal(transmute([]byte)st.str(r,"body"),&g)!=nil { return {},"invalid sync identity" }
	return g,""
}

sync_instructor_id :: proc(s: ^st.Store) -> (string,string) {
	g,err := grant(s)
	if err==st.NOT_FOUND { return "","" }
	return g.instructor_id,err
}

validate_sync_profile :: proc(s: ^st.Store,p: wire.ClassPackage) -> string {
	if p.credentials==nil { return "" }
	id,err := sync_instructor_id(s)
	if err!="" { return err }
	if id!="" {
		if id!=p.credentials.instructor_id { return "saved profile belongs to another instructor" }
		return ""
	}
	expected: map[string]bool
	for course in p.courses { expected[course.source_id]=true }
	existing,e := st.rows(s,"SELECT source_id FROM courses")
	if e!="" { return e }
	for row in existing {
		if !expected[st.str(row,"source_id")] { return "legacy profile has ambiguous class scope; preserve it and use a separate database" }
	}
	return ""
}

configure_sync :: proc(s: ^st.Store,p: wire.ClassPackage) -> string {
	if err := st.begin(s); err!="" { return err }
	if err := bind_identity(s,p); err!="" { st.rollback(s); return err }
	return st.commit(s)
}

@(private)
bind_identity :: proc(s: ^st.Store,p: wire.ClassPackage) -> string {
	cred,identity := p.credentials,p.sync
	if cred==nil { return "" }
	if identity==nil || identity.schema_version!=1 || cred.schema_version!=1 ||
	   identity.dataset_id!=p.dataset_id || cred.dataset_id!=p.dataset_id ||
	   cred.session_id!=identity.session_id || cred.instructor_id!=identity.instructor_id ||
	   cred.upload_token=="" || cred.server=="" { return "invalid sync identity" }
	old,err := grant(s)
	if err!="" && err!=st.NOT_FOUND { return err }
	if err=="" && (old.session_id!=cred.session_id || old.dataset_id!=cred.dataset_id || old.instructor_id!=cred.instructor_id) {
		return "sync identity cannot change"
	}
	if len(identity.courses)!=len(p.courses) { return "incomplete canonical roster" }
	courses: map[string]wire.ClassInput
	for source in p.courses { courses[source.source_id]=source }
	if err = st.exec(s,"DELETE FROM sync_scope"); err!="" { return err }
	for course in identity.courses {
		source,ok := courses[course.source_id]
		if !ok || course.class_id=="" || len(source.swimmers)!=len(course.swimmers) { return "canonical course mismatch" }
		delete_key(&courses,course.source_id)
		err = st.exec(s,"INSERT INTO sync_scope SELECT id FROM courses WHERE dataset_id=? AND source_id=?",p.dataset_id,course.source_id)
		if err!="" { return err }
		people: map[string]bool
		for pupil in source.swimmers { people[pupil.source_id]=true }
		for pupil in course.swimmers {
			if !people[pupil.source_id] || pupil.enrollment_id=="" { return "canonical swimmer mismatch" }
			delete_key(&people,pupil.source_id)
			local,e := st.one(s,`SELECT e.id FROM enrollments e JOIN courses c ON c.id=e.course_id
				JOIN swimmers w ON w.id=e.swimmer_id WHERE c.dataset_id=? AND c.source_id=? AND w.source_id=?`,
				p.dataset_id,course.source_id,pupil.source_id)
			if e!="" { return e }
			id := st.str(local,"id")
			prior,status := st.one(s,"SELECT * FROM sync_mapping WHERE local_id=? OR remote_id=?",id,pupil.enrollment_id)
			if status!="" && status!=st.NOT_FOUND { return status }
			if status=="" && (st.str(prior,"local_id")!=id || st.str(prior,"class_id")!=course.class_id || st.str(prior,"remote_id")!=pupil.enrollment_id) {
				return "canonical identity cannot change"
			}
			if status==st.NOT_FOUND {
				if err = st.exec(s,"INSERT INTO sync_mapping VALUES(?,?,?)",id,course.class_id,pupil.enrollment_id); err!="" { return err }
			}
		}
	}
	if err = st.exec(s,"UPDATE enrollments SET active=0 WHERE course_id NOT IN(SELECT course_id FROM sync_scope)"); err!="" { return err }
	g := Upload_Grant{cred.server,cred.upload_token,cred.session_id,cred.dataset_id,cred.instructor_id,cred.expires_at}
	body,status := json.marshal(g)
	if status!=nil { return "invalid sync identity" }
	return st.exec(s,"INSERT OR REPLACE INTO sync_config VALUES(1,?)",string(body))
}
