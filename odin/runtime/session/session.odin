package session

import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "../../curriculum"
import "../../platform/curl"
import "../../platform/instance"
import "../../platform/memory"
import st "../../repository/store"
import results "../../repository/sync"
import wire "../../transfer"
import "../profiles"

Fetch :: proc(server,code:string,cancel:^bool) -> (wire.ClassPackage,string)
Event :: enum { None, Login, Logout }

// Keep stationary from init through close. UI owns the public fields. Drain
// workflow saves before logout or close. Only poll publishes a worker result.
Session :: struct {
	store: ^st.Store,
	err,notice,date: string,
	fetch: Fetch,
	perform: results.Transport,

	mem: memory.Lifetimes,
	base,fallback,saved: string,
	lock: instance.Lock,
	bundle: ^curriculum.Bundle,
	active: profiles.Database,
	worker: ^thread.Thread,
	cancel: bool,
	event: Event,
	code,next_code: string,
	result: struct {
		db: profiles.Database,
		err,notice,date: string,
	},
}

init :: proc(s:^Session,database,server:string,bundle:^curriculum.Bundle) -> (err:string) {
	if s.bundle!=nil || bundle==nil || database=="" || strings.contains(database,"\x00") { return "Invalid session configuration." }
	if !memory.init(&s.mem) { return "Cannot allocate session." }
	defer if err!="" { instance.close(&s.lock); memory.destroy(&s.mem); s^={} }
	caller := context.temp_allocator
	context.allocator=s.mem.frame
	context.temp_allocator=s.mem.frame
	defer free_all(s.mem.frame)
	dir := os.dir(database)
	if dir=="" { dir="." }
	if status := os.make_directory_all(dir,{.Read_User,.Write_User,.Execute_User}); status!=nil && status!=.Exist { return "Cannot create database directory." }
	base,e := os.get_absolute_path(database,context.allocator)
	if e==.Not_Exist {
		parent,status := os.get_absolute_path(dir,context.allocator)
		if status!=nil { return "Cannot resolve database directory." }
		base,e=os.join_path({parent,os.base(database)},context.allocator)
	}
	if e!=nil { return "Cannot resolve database path." }
	status:instance.Error
	s.lock,status=instance.acquire(base)
	if status!=nil { return profiles.IN_USE }
	index,problem := profiles.load(base)
	if problem!="" { return strings.clone(problem,caller) }
	db,open_err := st.open(base,bundle)
	if open_err!="" { return strings.clone(open_err,caller) }
	err=profiles.register_store(&index,&db)
	close_err := st.close(&db)
	if err!="" { return strings.clone(err,caller) }
	if close_err!="" { return strings.clone(close_err,caller) }
	s.base=strings.clone(base,s.mem.session)
	s.fallback=strings.clone(server,s.mem.session)
	s.saved=strings.clone(index.share_server,s.mem.session)
	s.bundle,s.fetch,s.perform=bundle,wire.fetch_shared_package,curl.perform
	return ""
}

server :: proc(s:^Session) -> string {
	return s.saved if strings.trim_space(s.saved)!="" else s.fallback
}

busy :: proc(s:^Session) -> bool { return s.worker!=nil }

save_server :: proc(s:^Session,value:string) -> string {
	if busy(s) || s.bundle==nil { return "Please finish signing in or out first." }
	caller := context.temp_allocator
	context.allocator=s.mem.frame
	context.temp_allocator=s.mem.frame
	defer free_all(s.mem.frame)
	index,err := profiles.load(s.base)
	if err!="" { return strings.clone(err,caller) }
	index.share_server=strings.trim_right(strings.trim_space(value),"/")
	if err=profiles.save(s.base,index); err!="" { return strings.clone(err,caller) }
	s.saved=strings.clone(index.share_server,s.mem.session)
	return ""
}

start :: proc(s:^Session,event:Event,code:string) -> string {
	context.allocator=s.mem.frame
	s.worker=thread.create(worker)
	if s.worker==nil { return "Cannot start session worker." }
	s.cancel,s.event,s.code=false,event,strings.clone(code)
	s.err=""
	s.result={}
	if event==.Logout {
		s.store=nil
		s.notice="Finishing result upload; saved work stays on this device"
	}
	s.worker.data=s
	thread.start(s.worker)
	return ""
}

login :: proc(s:^Session,code:string) -> string {
	if s.bundle==nil || s.store!=nil { return "Session unavailable." }
	if busy(s) {
		if s.event==.Logout { return "Finishing logout. Please try the code again shortly." }
		if !sync.atomic_load(&s.cancel) || s.next_code!="" { return "Already signing in." }
		// A cancelled fetch may still be unwinding. Serialize its replacement
		// so a stale completion cannot release or publish the new database.
		s.next_code=strings.clone(code,s.mem.screen)
		return ""
	}
	return start(s,.Login,code)
}

cancel_login :: proc(s:^Session) {
	if busy(s) && s.event==.Login {
		s.next_code=""
		sync.atomic_store(&s.cancel,true)
	}
}

logout :: proc(s:^Session) -> string {
	if busy(s) || s.store==nil { return "No active instructor session." }
	return start(s,.Logout,"")
}

worker :: proc(t:^thread.Thread) {
	s := (^Session)(t.data)
	context.allocator=s.mem.frame
	context.temp_allocator=s.mem.frame
	if s.event==.Logout {
		s.result.notice=upload_on_logout(s)
		s.result.err=profiles.release(&s.active)
		return
	}
	s.result.err=redeem(s)
}

redeem :: proc(s:^Session) -> string {
	p,err := s.fetch(server(s),s.code,&s.cancel)
	if err!="" || sync.atomic_load(&s.cancel) { return err }
	index,e := profiles.load(s.base)
	if e!="" { return e }
	recovered:bool
	s.result.db,recovered,err=profiles.import_package(s.base,&index,s.bundle,p)
	if err!="" || sync.atomic_load(&s.cancel) { return err }
	db := &s.result.db.store
	s.result.notice=refresh(s,db,index,p.credentials,recovered)
	row,_ := st.one(db,`SELECT COALESCE((SELECT date FROM lessons WHERE
		(NOT EXISTS(SELECT 1 FROM sync_config) OR course_id IN(SELECT course_id FROM sync_scope))
		AND julianday(date) IS NOT NULL ORDER BY abs(julianday(date)-julianday(date('now','localtime'))),date LIMIT 1),
		date('now','localtime')) AS chosen`)
	s.result.date=st.str(row,"chosen")
	return ""
}

poll :: proc(s:^Session) -> Event {
	if !busy(s) || !thread.is_done(s.worker) { return .None }
	return finish(s)
}

finish :: proc(s:^Session) -> Event {
	context.allocator=s.mem.frame
	thread.join(s.worker)
	thread.destroy(s.worker)
	s.worker=nil
	event := s.event
	s.event=.None
	if s.cancel {
		profiles.release(&s.result.db)
		next := s.next_code
		s.next_code=""
		s.result,s.code={},""
		free_all(s.mem.frame)
		if next!="" {
			s.err=start(s,.Login,next)
			if s.err!="" { return .Login }
		}
		return .None
	}
	free_all(s.mem.screen)
	s.err=strings.clone(s.result.err,s.mem.screen)
	s.notice=strings.clone(s.result.notice,s.mem.screen)
	s.date=strings.clone(s.result.date,s.mem.screen)
	if event==.Login && s.err=="" {
		s.active=s.result.db
		s.store=&s.active.store
		s.store.path=strings.clone(s.store.path,s.mem.screen)
	}
	s.result,s.code={},""
	free_all(s.mem.frame)
	return event
}

close :: proc(s:^Session) -> (err:string) {
	if s.bundle==nil { return "" }
	cancel_login(s)
	if busy(s) && finish(s)==.Logout { err=s.err }
	if s.store!=nil {
		context.allocator=s.mem.frame
		context.temp_allocator=s.mem.frame
		upload_on_logout(s)
		err=profiles.release(&s.active)
	}
	if instance.close(&s.lock)!=nil || err!="" { err="Could not close the instructor session." }
	memory.destroy(&s.mem)
	s^={}
	return
}
