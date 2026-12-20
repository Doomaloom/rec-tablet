package profiles

import "core:fmt"
import "core:os"
import "core:testing"
import "../../curriculum"
import "../../platform/files"
import "../../platform/instance"
import st "../../repository/store"
import wire "../../transfer"

@(test)
go_format :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	dir,e := os.make_directory_temp("","index",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	base := fmt.aprintf("%s/db",dir)
	path := fmt.aprintf("%s.profiles.json",base)
	data := `{"active":"ZABUZWFjaGVy","profiles":[{"key":"ZABUZWFjaGVy","datasetId":"d","instructor":"Teacher","path":"/saved"}],"shareServer":"https://example.invalid"}`
	testing.expect(t,files.write_atomic(path,transmute([]byte)data)==nil)
	index,err := load(base)
	if !testing.expect(t,err=="" && len(index.profiles)==1,err) { return }
	testing.expect(t,index.active==key("d","Teacher") && index.share_server=="https://example.invalid")
	testing.expect(t,digest(index.active)=="694bea56ca4b927eeec822cad098ff7631d4eb9f936d9b80e9fa4ffd2e7e639e")
	testing.expect(t,register(&index,{"",index.active,"d","Teacher",base},base)=="")
	testing.expect(t,index.profiles[0].path=="/saved")
	testing.expect(t,files.write_atomic(path,[]byte{123})==nil)
	_,err=load(base)
	testing.expect(t,err==INVALID)
}

@(test)
incompatible_base :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	dir,e := os.make_directory_temp("","migration",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	base := fmt.aprintf("%s/db",dir)
	lock,status := instance.acquire(base)
	if !testing.expect(t,status==nil) { return }
	defer instance.close(&lock)
	b:curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,err := st.open(base,&b)
	if !testing.expect(t,err=="",err) { return }
	testing.expect(t,st.exec(&db,"INSERT INTO meta VALUES ('dataset_id','d'),('instructor','Teacher')")=="")
	testing.expect(t,st.exec(&db,"INSERT INTO courses VALUES ('c','d','old','Course','Splash1','09:00','A',?)",b.current.version)=="")
	index:Index
	testing.expect(t,register_store(&index,&db)=="")
	testing.expect(t,st.close(&db)=="")
	raw := `{"package":{"schemaVersion":1,"kind":"rec-tablet-classes","datasetId":"d","instructor":"Teacher",
		"courses":[{"sourceId":"new","name":"Course","level":"splash 1","startTime":"10:00","lessonDates":["2026-01-02"],"swimmers":[]}],
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i","courses":[{"sourceId":"new","classId":"C","swimmers":[]}]}},
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i","uploadToken":"send","readToken":"pull"}}`
	p,problem := wire.decode_shared_package(transmute([]byte)raw,"https://example.invalid")
	if !testing.expect(t,problem=="",problem) { return }
	path := fresh(base,index,key("d","id:i"))
	testing.expect(t,os.make_directory(os.dir(path))==nil)
	held,state := instance.acquire(path)
	if !testing.expect(t,state==nil) { return }
	_,_,err=import_package(base,&index,&b,p)
	testing.expect(t,err==IN_USE && !os.exists(path))
	instance.close(&held)
	target,_,issue := import_package(base,&index,&b,p)
	if !testing.expect(t,issue=="",issue) { return }
	defer release(&target)
	testing.expect(t,target.store.path==path && len(index.profiles)==2 && index.active==key("d","id:i"))
	db,err=st.open(base,&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&db)
	row,read_err := st.one(&db,"SELECT source_id FROM courses")
	testing.expect(t,read_err=="" && st.str(row,"source_id")=="old")
}
