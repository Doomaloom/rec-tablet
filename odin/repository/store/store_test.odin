package store

import "core:fmt"
import "core:os"
import "core:testing"
import "core:strings"
import c "../../curriculum"

@(test)
upgrade_and_capture :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "lesson-store",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	path := fmt.aprintf("%s/test.db",dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := open(path,&b)
	if !testing.expect(t,err=="",err) { return }
	defer if s.db != nil { close(&s) }
	check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }
	check(t,exec(&s,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.previous.version))
	check(t,schema(&s,`INSERT INTO swimmers VALUES ('w','d','w','Example');
		INSERT INTO enrollments VALUES ('e','c','w','Splash1',1);
		INSERT INTO lessons VALUES ('l','c','2026-01-01');
		INSERT INTO attempts SELECT 'a','e','l','Splash1:1',curriculum_version,'1','2',1 FROM courses;
		INSERT INTO results VALUES ('a','z','successful');
		INSERT INTO drafts VALUES ('a','{"z":"successful","y":"unmarked"}','3');
		INSERT INTO sync_config VALUES (1,'{"SessionID":"S","DatasetID":"A\u0026B\u003c\u003e\u2028\u2029"}');
		INSERT INTO sync_mapping VALUES ('e','C','E');
		DROP TABLE sync_scope;
		DROP TABLE timed_attempts;
		DROP TABLE lesson_plans;
		PRAGMA user_version=1`))
	check(t,close(&s))
	s,err = open(path,&b)
	if !testing.expect(t,err=="",err) { return }
	r,e1 := one(&s,"SELECT curriculum_version FROM courses JOIN sync_scope ON course_id=id")
	check(t,e1)
	testing.expect(t,str(r,"curriculum_version")==b.current.version)
	items,e2 := list_attempts(&s,"e","Splash1:1",b.current.version)
	check(t,e2)
	testing.expect(t,len(items)==1 && items[0].curriculum_version==b.previous.version && !items[0].editing)
	old,e3 := translated_attempts(&s,"e","Splash1:1",b.current.version)
	check(t,e3)
	testing.expect(t,len(old)==1 && old[0].source_id=="a")
	queue,e4 := rows(&s,"SELECT * FROM sync_outbox")
	check(t,e4)
	if !testing.expect(t,len(queue)==1) { return }
	head := str(queue[0],"operation_id")
	testing.expect(t,strings.contains(str(queue[0],"body"),`A\u0026B\u003c\u003e\u2028\u2029`))
	check(t,begin(&s))
	check(t,commit(&s))
	stable,stable_err := one(&s,"SELECT operation_id FROM sync_outbox")
	check(t,stable_err)
	testing.expect(t,str(stable,"operation_id")==head)
	testing.expect(t,len(head)==36 && strings.contains(str(queue[0],"body"),`"results":[{"status":"successful","subskillId":"z"}]`))
	check(t,begin(&s))
	check(t,exec(&s,"INSERT INTO timed_attempts VALUES ('a',2,1,1000)"))
	check(t,exec(&s,"UPDATE sync_outbox SET frozen=1"))
	check(t,commit(&s))
	r,err = one(&s,"SELECT * FROM sync_outbox ORDER BY seq DESC LIMIT 1")
	check(t,err)
	testing.expect(t,strings.contains(str(r,"body"),`"timed":{"elapsedMs":1000,"lapsCompleted":1,"lapsRequired":2}`))
	check(t,begin(&s))
	check(t,exec(&s,"UPDATE attempts SET submitted_at=NULL"))
	check(t,commit(&s))
	check(t,begin(&s))
	check(t,commit(&s))
	queue,err = rows(&s,"SELECT * FROM sync_outbox ORDER BY seq")
	check(t,err)
	testing.expect(t,len(queue)==2 && str(queue[0],"operation_id")==head && strings.contains(str(queue[1],"body"),`"action":"delete"`))
	check(t,exec(&s,"PRAGMA user_version=3"))
	check(t,close(&s))
	s,err = open(path,&b)
	testing.expect(t,err!="" && s.db==nil)
}
