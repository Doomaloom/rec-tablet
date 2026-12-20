package classes

import "core:fmt"
import "core:os"
import "core:testing"
import c "../../curriculum"
import st "../store"

@(test)
scope_and_plan :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "classes",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := st.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }
	check(t,st.exec(&s,`INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?1),
		('b','d','b','Hidden','Splash1','10:00','B',?1)`,b.current.version))
	check(t,st.schema(&s,`INSERT INTO swimmers VALUES ('p','d','p','Example'),('i','d','i','A');
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',id!='i' FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2026-01-01'),('h','b','2026-01-02');
		INSERT INTO lesson_plans VALUES ('l','{"date":"2026-01-01","curriculumLevel":"Splash1","rows":[{"skill":"Kick","workout":{"laps":3}}]}')`))
	_,wrong := check_lesson(&s,"p","h")
	testing.expect(t,wrong=="the swimmer and lesson belong to different courses")
	check(t,st.schema(&s,`INSERT INTO sync_config VALUES (1,'{"SessionID":"S","DatasetID":"D"}');
		INSERT INTO sync_scope VALUES ('c')`))
	_,hidden := check_lesson(&s,"p","h")
	testing.expect(t,hidden=="this class is no longer assigned; saved history is preserved")
	days,e1 := dates(&s)
	check(t,e1)
	testing.expect(t,len(days)==1 && days[0]=="2026-01-01")
	courses,e2 := list_courses(&s,"2026-01-01")
	check(t,e2)
	testing.expect(t,len(courses)==1 && courses[0].lesson_id=="l")
	people,e3 := list_roster(&s,"c")
	check(t,e3)
	testing.expect(t,len(people)==2 && people[0].active && !people[1].active)
	plan,e4 := lesson_plan(&s,"l")
	check(t,e4)
	testing.expect(t,plan!=nil && len(plan.rows)==1 && plan.rows[0].workout==`{"laps":3}`)
	plan,err = lesson_plan(&s,"h")
	check(t,err)
	testing.expect(t,plan==nil)
}
