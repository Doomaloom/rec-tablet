package repository_sync

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import c "../../curriculum"
import "../../platform/curl"
import wire "../../transfer"
import "../assessment"
import "../attendance"
import st "../store"

Fake :: struct {
	t: ^testing.T,
	read,receipt: string,
	calls: [dynamic]string,
	reject_first: bool,
}

perform_fake :: proc(req: curl.Request) -> (curl.Response,curl.Error) {
	f := (^Fake)(context.user_ptr)
	reply := f.read
	if req.endpoint==.Upload {
		testing.expect(f.t,req.token=="upload" && !strings.contains(req.body,"Private") && !strings.contains(req.body,"upload"))
		append(&f.calls,strings.clone(req.body,f.calls.allocator))
		if f.receipt=="disconnect" { return {},.Network }
		if f.receipt=="unavailable" { return {status=503},.HTTP_Status }
		msg: struct { schemaVersion: int, operations: []struct { operationId: string } }
		if json.unmarshal(transmute([]byte)req.body,&msg)!=nil { return {},.Invalid_Request }
		testing.expect(f.t,msg.schemaVersion==1 && len(msg.operations)>0 && len(msg.operations)<=200)
		receipts := make([]Receipt,len(msg.operations))
		for op,i in msg.operations {
			status := f.receipt
			if f.reject_first && len(f.calls)==1 { status="rejected" }
			receipts[i] = {op.operationId,status,wire.JSON_Integer(len(f.calls))}
		}
		body,status := json.marshal(Upload_Response{1,receipts})
		if status!=nil { return {},.Invalid_Request }
		reply = string(body)
	} else {
		testing.expect(f.t,req.token=="read" && req.endpoint==.Read && req.body=="")
	}
	out: curl.Response
	out.status = 200
	append(&out.body,..transmute([]byte)reply)
	return out,nil
}

check :: proc(t: ^testing.T,err: string) { testing.expect(t,err=="",err) }

fixture :: proc(t: ^testing.T,dir: string) -> st.Store {
	b := new(c.Bundle)
	if !testing.expect(t,c.init(b)) { return {} }
	s,err := st.open(fmt.aprintf("%s/db",dir),b)
	if !testing.expect(t,err=="",err) { return {} }
	check(t,st.exec(&s,"INSERT INTO courses VALUES ('c','d','c','Private','Splash1','09:00','A',?)",b.current.version))
	check(t,st.schema(&s,`INSERT INTO swimmers VALUES ('w','d','w','Private');
		INSERT INTO enrollments VALUES ('e','c','w','Splash1',1);
		INSERT INTO lessons VALUES ('l','c','2026-01-01');
		INSERT INTO sync_config VALUES (1,'{"Server":"https://example.invalid","SessionID":"S","DatasetID":"D","InstructorID":"I","UploadToken":"upload"}');
		INSERT INTO sync_mapping VALUES ('e','C','E');
		INSERT INTO sync_scope VALUES ('c')`))
	return s
}

credentials :: proc() -> wire.SyncCredentials {
	return {server="https://example.invalid",read_token="read",session_id="S",dataset_id="D",instructor_id="I"}
}

expect_queue :: proc(t: ^testing.T,s: ^st.Store,pending,review: int) {
	p,r,err := sync_status(s)
	testing.expectf(t,p==pending && r==review && err=="","pending=%d review=%d err=%s",p,r,err)
}

@(test)
retry_and_review :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","retry",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := fixture(t,dir)
	if s.db==nil { return }
	defer st.close(&s)
	f := Fake{t=t,calls=make([dynamic]string),receipt="disconnect"}
	context.user_ptr = &f
	check(t,attendance.set_attendance(&s,"e","l","present"))
	testing.expect(t,upload_pending(&s,nil,perform_fake)!="")
	check(t,attendance.set_attendance(&s,"e","l","absent"))
	expect_queue(t,&s,2,0)
	f.receipt = "already_accepted"
	check(t,upload_pending(&s,nil,perform_fake))
	if !testing.expect(t,len(f.calls)==3) { return }
	testing.expect(t,f.calls[0]==f.calls[1] && strings.contains(f.calls[2],`"baseRevision":2`))
	expect_queue(t,&s,0,0)
	check(t,attendance.set_attendance(&s,"e","l","unmarked"))
	f.receipt = "pending_review"
	check(t,upload_pending(&s,nil,perform_fake))
	check(t,attendance.set_attendance(&s,"e","l","present"))
	check(t,upload_pending(&s,nil,perform_fake))
	expect_queue(t,&s,1,1)
	review,err := st.one(&s,"SELECT operation_id FROM sync_review")
	check(t,err)
	f.read,_ = strings.replace_all(`{"schemaVersion":1,"conflicts":[{"operation":{"operationId":"ID"},"resolved":true}]}`,"ID",st.str(review,"operation_id"))
	cred := credentials()
	check(t,read_accepted(&s,&cred,nil,perform_fake))
	expect_queue(t,&s,1,0)
	f.receipt = "accepted"
	check(t,upload_pending(&s,nil,perform_fake))
	expect_queue(t,&s,0,0)
}

@(test)
rejected_batch_does_not_starve :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","backlog",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := fixture(t,dir)
	if s.db==nil { return }
	defer st.close(&s)
	f := Fake{t=t,calls=make([dynamic]string),receipt="accepted",reject_first=true}
	context.user_ptr = &f
	check(t,st.begin(&s))
	check(t,st.exec(&s,`WITH RECURSIVE series(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM series WHERE i<201)
		INSERT INTO attempts SELECT 'id'||i,'e','l','Splash1:1',?,'1','2',0 FROM series`,s.bundle.current.version))
	check(t,st.commit(&s))
	testing.expect(t,upload_pending(&s,nil,perform_fake)=="results server rejected some results; queue retained")
	expect_queue(t,&s,200,0)
	check(t,upload_pending(&s,nil,perform_fake))
	expect_queue(t,&s,0,0)
	testing.expect(t,len(f.calls)==3 && f.calls[0]==f.calls[2])
}

@(test)
remote_history_and_drafts :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","pull",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := fixture(t,dir)
	if s.db==nil { return }
	defer st.close(&s)
	f := Fake{t=t,calls=make([dynamic]string)}
	context.user_ptr = &f
	cred := credentials()
	input,_ := strings.replace_all(`{"schemaVersion":1,"records":[{
		"sessionId":"S","datasetId":"D","classId":"C","enrollmentId":"E","recordId":"a",
		"kind":"attempt","action":"upsert","lessonDate":"2026-01-01","curriculumVersion":"VERSION",
		"revision":4,"success":true,"payload":{"skillId":"Splash1:1",
		"createdAt":"2026-01-01T10:00:00Z","submittedAt":"2026-01-01T10:10:00.000123+00:00",
		"results":[{"subskillId":"Splash1:1:2","status":"successful"},{"subskillId":"Splash1:1:1","status":"successful"}],
		"timed":{"lapsRequired":2,"lapsCompleted":3,"elapsedMs":1234}}}]}`,"VERSION",s.bundle.current.version)
	f.read,_ = strings.replace_all(input,"Splash1:1:2","invalid")
	testing.expect(t,read_accepted(&s,&cred,nil,perform_fake)=="invalid submitted criterion")
	f.read = input
	check(t,read_accepted(&s,&cred,nil,perform_fake))
	check(t,st.begin(&s))
	check(t,st.commit(&s))
	expect_queue(t,&s,0,0)
	a,err := st.get_attempt(&s,"a")
	check(t,err)
	testing.expect(t,a.success)
	check(t,assessment.edit_attempt(&s,"a"))
	f.read,_ = strings.replace_all(input,"upsert","delete")
	check(t,read_accepted(&s,&cred,nil,perform_fake))
	_,err = st.get_attempt(&s,"a")
	check(t,err)
	check(t,st.exec(&s,"DELETE FROM drafts"))
	check(t,read_accepted(&s,&cred,nil,perform_fake))
	_,err = st.get_attempt(&s,"a")
	testing.expect(t,err==st.NOT_FOUND)
	check(t,st.begin(&s))
	check(t,st.commit(&s))
	expect_queue(t,&s,0,0)
}

@(test)
pull_scope_atomicity_and_revision :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","pull-scope",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := fixture(t,dir)
	if s.db==nil { return }
	defer st.close(&s)
	f := Fake{t=t,calls=make([dynamic]string)}
	context.user_ptr = &f
	cred := credentials()
	rec := Record{
		session_id="S",dataset_id="D",class_id="C",enrollment_id="E",record_id="attendance:E:2026-01-01",
		kind="attendance",action="upsert",lesson_date="2026-01-01",version=s.bundle.previous.version,
		revision=4,payload=`{"status":"present"}`,
	}
	pull :: proc(s: ^st.Store,cred: ^wire.SyncCredentials,records: []Record) -> string {
		data,status := json.marshal(Read_Response{schema_version=1,records=records})
		if status!=nil { return "encoding error" }
		(^Fake)(context.user_ptr).read = string(data)
		return read_accepted(s,cred,nil,perform_fake)
	}
	bad := rec
	bad.class_id = "other"
	testing.expect(t,pull(&s,&cred,[]Record{rec,bad})=="result identity outside local roster")
	before,err := attendance.attendance_for(&s,"l")
	check(t,err)
	testing.expect(t,len(before)==0)
	check(t,pull(&s,&cred,[]Record{rec}))
	check(t,st.begin(&s))
	check(t,st.commit(&s))
	expect_queue(t,&s,0,0)
	rec.revision = 3
	rec.payload = `{"status":"absent"}`
	check(t,pull(&s,&cred,[]Record{rec}))
	current,e1 := attendance.attendance_for(&s,"l")
	check(t,e1)
	testing.expect(t,current["e"]=="present")
	check(t,attendance.set_attendance(&s,"e","l","unmarked"))
	rec.revision = 5
	check(t,pull(&s,&cred,[]Record{rec}))
	current,err = attendance.attendance_for(&s,"l")
	check(t,err)
	testing.expect(t,current["e"]=="unmarked")
	expect_queue(t,&s,1,0)
	cancel := true
	testing.expect(t,upload_pending(&s,&cancel,perform_fake)!="" && len(f.calls)==0)
	f.receipt = "accepted"
	check(t,upload_pending(&s,nil,perform_fake))
	testing.expect(t,len(f.calls)==1 && strings.contains(f.calls[0],`"baseRevision":4`))
	expect_queue(t,&s,0,0)
}

// Dynamic errors must still be readable after a failed transaction has
// unwound and the upload batch or pulled record arena has been destroyed.
@(test)
scratch_error_lifetimes :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	dir,e := os.make_directory_temp("","sync-errors",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := fixture(t,dir)
	if s.db==nil { return }
	defer st.close(&s)
	f := Fake{t=t,calls=make([dynamic]string),receipt="unavailable"}
	context.user_ptr=&f
	cred := credentials()
	check(t,st.exec(&s,`CREATE TRIGGER fail_pull BEFORE INSERT ON attendance
		BEGIN SELECT RAISE(ABORT,'failed test record'); END`))
	f.read,_=strings.replace_all(`{"schemaVersion":1,"records":[{"sessionId":"S","datasetId":"D",
		"classId":"C","enrollmentId":"E","recordId":"attendance:E:2026-01-01","kind":"attendance",
		"action":"upsert","lessonDate":"2026-01-01","curriculumVersion":"VERSION",
		"revision":1,"payload":{"status":"present"}}]}`,"VERSION",s.bundle.current.version)
	testing.expect(t,read_accepted(&s,&cred,nil,perform_fake)=="failed test record")
	check(t,st.exec(&s,"DROP TRIGGER fail_pull"))
	check(t,attendance.set_attendance(&s,"e","l","present"))
	testing.expect(t,upload_pending(&s,nil,perform_fake)=="results server returned 503")
	expect_queue(t,&s,1,0)
	f.receipt="accepted"
	check(t,upload_pending(&s,nil,perform_fake))
	testing.expect(t,len(f.calls)==2 && f.calls[0]==f.calls[1])
	expect_queue(t,&s,0,0)
}
