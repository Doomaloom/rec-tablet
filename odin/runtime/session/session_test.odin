package session

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:thread"
import "core:time"
import "../../curriculum"
import "../../platform/curl"
import "../../platform/instance"
import "../../repository/attendance"
import st "../../repository/store"
import wire "../../transfer"
import "../profiles"

fetch_fake :: proc(server,code:string,cancel:^bool) -> (wire.ClassPackage,string) {
	if code=="fail" { return {},wire.NO_CONNECTION }
	raw,_ := strings.replace_all(`{"package":{"schemaVersion":1,"kind":"rec-tablet-classes","datasetId":"d","instructor":"Teacher",
		"courses":[{"sourceId":"c","name":"Course","level":"splash 1","startTime":"10:00","lessonDates":["2026-01-02"],
		"swimmers":[{"sourceId":"p","name":"Example"}]}],
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"%s",
			"courses":[{"sourceId":"c","classId":"C","swimmers":[{"sourceId":"p","enrollmentId":"E"}]}]}},
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"%s","uploadToken":"send-%s","readToken":"pull-%s"}}`,"%s",code)
	p,e := wire.decode_shared_package(transmute([]byte)raw,server)
	if code=="legacy" { p.credentials,p.sync=nil,nil }
	return p,e
}

calls: [dynamic]string
budgets: [dynamic]time.Duration

offline :: proc(req:curl.Request) -> (curl.Response,curl.Error) {
	limit := (^Deadline)(context.user_ptr).budget
	assert(req.cancel!=nil && req.timeout_ms>0 && req.timeout_ms<=int(limit/time.Millisecond))
	append(&budgets,limit)
	append(&calls,strings.clone(req.token,calls.allocator))
	return {},.Network
}

wait :: proc(s:^Session) -> Event {
	for busy(s) {
		if event := poll(s); event!=.None { return event }
		time.sleep(time.Millisecond)
	}
	return .None
}

check :: proc(t:^testing.T,err:string) { testing.expect(t,err=="",err) }

sign_in :: proc(t:^testing.T,s:^Session,code:string) -> bool {
	check(t,login(s,code))
	return testing.expect(t,wait(s)==.Login && s.err=="" && s.store!=nil && s.date=="2026-01-02",s.err)
}

sign_out :: proc(t:^testing.T,s:^Session) {
	check(t,logout(s))
	testing.expect(t,s.store==nil && login(s,"a")!="")
	testing.expect(t,wait(s)==.Logout && s.err=="",s.err)
}

@(test)
boundaries :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	calls=make([dynamic]string)
	budgets=make([dynamic]time.Duration)
	dir,e := os.make_directory_temp("","sessions",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	base := fmt.aprintf("%s/inner/base",dir)
	b:curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	s,other:Session
	if err := init(&s,base,"fallback",&b); !testing.expect(t,err=="",err) { return }
	defer close(&s)
	s.fetch,s.perform=fetch_fake,offline
	testing.expect(t,init(&other,base,"",&b)==profiles.IN_USE)
	check(t,save_server(&s," https://example.invalid// "))
	testing.expect(t,server(&s)=="https://example.invalid")
	check(t,login(&s,"fail"))
	testing.expect(t,wait(&s)==.Login && s.err==wire.NO_CONNECTION && s.store==nil)
	check(t,login(&s,"legacy"))
	thread.join(s.worker)
	cancel_login(&s)
	if !sign_in(t,&s,"a") { return }
	first := strings.clone(s.store.path)
	testing.expect(t,first==profiles.fresh(s.base,{},profiles.key("d","Teacher")))
	testing.expect(t,strings.contains(s.notice,"local work preserved"))
	pair,err := st.one(s.store,"SELECT e.id,l.id lesson FROM enrollments e JOIN lessons l ON l.course_id=e.course_id")
	check(t,err)
	check(t,attendance.set_attendance(s.store,st.str(pair,"id"),st.str(pair,"lesson"),"present"))
	sign_out(t,&s)
	testing.expect(t,strings.contains(s.notice,"will retry") && !strings.contains(s.notice,"Teacher"))
	if !sign_in(t,&s,"b") { return }
	testing.expect(t,first!=s.store.path && strings.contains(s.notice,"1 earlier results waiting"))
	testing.expectf(t,len(calls)==4 && calls[0]=="pull-a" && calls[1]=="send-a" && calls[2]=="send-a" && calls[3]=="pull-b","calls=%v",calls)
	// One queued mark gets 5.1 seconds at logout and 1.1 seconds as
	// another profile. Neither changes the active read deadline.
	testing.expectf(t,len(budgets)==4 && budgets[0]==5*time.Second && budgets[1]==5100*time.Millisecond &&
		budgets[2]==1100*time.Millisecond && budgets[3]==5*time.Second,"budgets=%v",budgets)
	sign_out(t,&s)
	if !sign_in(t,&s,"legacy") { return }
	testing.expect(t,first!=s.store.path && strings.contains(s.notice,"Import-only"))
	sign_out(t,&s)
	lock,status := instance.acquire(first)
	testing.expect(t,status==nil)
	check(t,login(&s,"a"))
	testing.expect(t,wait(&s)==.Login && s.err==profiles.IN_USE && s.store==nil)
	instance.close(&lock)
	testing.expect(t,os.remove(first)==nil)
	if !sign_in(t,&s,"a") { return }
	testing.expect(t,strings.contains(s.notice,"not found"))
	check(t,close(&s))
	check(t,init(&s,base,"fallback",&b))
	testing.expect(t,s.store==nil && server(&s)=="https://example.invalid")
}

@(test)
startup_schema_error :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	dir,e := os.make_directory_temp("","schema-error",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	base := fmt.aprintf("%s/db",dir)
	b:curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,problem := st.open(base,&b)
	if !testing.expect(t,problem=="",problem) { return }
	check(t,st.exec(&db,"ALTER TABLE curricula RENAME TO missing_curricula"))
	check(t,st.close(&db))
	s:Session
	// The SQLite message must survive failed startup and lock release.
	for _ in 0..<2 {
		err := init(&s,base,"",&b)
		testing.expect(t,strings.contains(err,"no such table: curricula"),err)
		testing.expect(t,s.bundle==nil && s.lock.file==nil)
	}
}
