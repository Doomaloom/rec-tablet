package session

import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sync"
import "core:time"
import "../../platform/curl"
import st "../../repository/store"
import results "../../repository/sync"
import repo "../../repository/transfer"
import wire "../../transfer"
import "../profiles"

// Each batch shares the remaining wall-clock budget of its entire queue.
Deadline :: struct {
	start: time.Tick,
	budget: time.Duration,
	perform: results.Transport,
}

bounded :: proc(req:curl.Request) -> (curl.Response,curl.Error) {
	d := (^Deadline)(context.user_ptr)
	ms := int((d.budget-time.tick_since(d.start))/time.Millisecond)
	if ms<=0 { return {},.Timeout }
	r := req
	r.timeout_ms=ms
	return d.perform(r)
}

upload :: proc(s:^Session,db:^st.Store,budget:time.Duration) -> string {
	d := Deadline{time.tick_now(),budget,s.perform}
	context.user_ptr=&d
	return results.upload_pending(db,&s.cancel,bounded)
}

budget :: proc(db:^st.Store,earlier:bool) -> time.Duration {
	n,_,_ := results.sync_status(db)
	base,limit := (1 if earlier else 5),(10 if earlier else 20)
	return min(time.Duration(base)*time.Second+time.Duration(n)*100*time.Millisecond,time.Duration(limit)*time.Second)
}

retry :: proc(s:^Session,index:profiles.Index,active:string) -> string {
	pending,review,failed := 0,0,false
	scratch:virtual.Arena
	if virtual.arena_init_growing(&scratch,1<<20)!=nil { return "Some earlier uploads could not finish; saved work will retry" }
	defer virtual.arena_destroy(&scratch)
	for p in index.profiles {
		if sync.atomic_load(&s.cancel) { break }
		if p.path==active { continue }
		// Only counts escape. Release the database before clearing its path.
		context.allocator=virtual.arena_allocator(&scratch)
		context.temp_allocator=context.allocator
		defer virtual.arena_free_all(&scratch)
		if !os.exists(p.path) { failed=true; continue }
		db,err := profiles.open(s.base,p.path,s.bundle)
		if err!="" { failed=true; continue }
		if upload(s,&db.store,budget(&db.store,true))!="" { failed=true }
		n,r,e := results.sync_status(&db.store)
		pending+=n
		review+=r
		if profiles.release(&db)!="" || e!="" { failed=true }
	}
	parts:[dynamic]string
	if pending>0 { append(&parts,fmt.aprintf("%d earlier results waiting to upload",pending)) }
	if review>0 { append(&parts,fmt.aprintf("%d earlier results need supervisor review",review)) }
	if failed { append(&parts,"Some earlier uploads could not finish; saved work will retry") }
	return strings.join(parts[:]," · ")
}

notice :: proc(db:^st.Store,upload_err,read_err:string,read:bool) -> string {
	unavailable :: "Saved locally; results status unavailable"
	id,err := repo.sync_instructor_id(db)
	if err!="" { return unavailable }
	if id=="" { return "Import-only session; work saved on this device" }
	n,r,e := results.sync_status(db)
	if e!="" { return unavailable }
	parts:[dynamic]string
	if upload_err!="" { append(&parts,"Saved locally; upload could not finish and will retry") }
	else if n==0 && r==0 { append(&parts,"Results uploaded") }
	else if n>0 { append(&parts,fmt.aprintf("%d results saved locally and waiting to upload",n)) }
	if r>0 { append(&parts,fmt.aprintf("%d results need supervisor review",r)) }
	if read { append(&parts,"Website results refreshed" if read_err=="" else "Website refresh unavailable; local work preserved") }
	return strings.join(parts[:]," · ")
}

refresh :: proc(s:^Session,db:^st.Store,index:profiles.Index,credentials:^wire.SyncCredentials,recovered:bool) -> string {
	earlier := retry(s,index,db.path)
	if sync.atomic_load(&s.cancel) { return "" }
	err := upload(s,db,budget(db,false))
	read_err := ""
	if credentials!=nil && !sync.atomic_load(&s.cancel) {
		d := Deadline{time.tick_now(),5*time.Second,s.perform}
		context.user_ptr=&d
		read_err=results.read_accepted(db,credentials,&s.cancel,bounded)
	}
	parts:[dynamic]string
	if recovered { append(&parts,"Earlier saved results on this tablet were not found. Your classes were loaded again.") }
	append(&parts,notice(db,err,read_err,credentials!=nil))
	if earlier!="" { append(&parts,earlier) }
	return strings.join(parts[:]," · ")
}

upload_on_logout :: proc(s:^Session) -> string {
	db := &s.active.store
	return notice(db,upload(s,db,budget(db,false)),"",false)
}
