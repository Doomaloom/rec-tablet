package feedback

import "core:fmt"
import "core:os"
import "core:testing"
import c "../../curriculum"
import st "../store"
import "../assessment"

@(test)
combined_feedback :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "feedback",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	path := fmt.aprintf("%s/db",dir)
	s,err := st.open_with_catalog(path,&b,&b.previous)
	if !testing.expect(t,err=="",err) { return }
	check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }
	check(t,st.exec(&s,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.previous.version))
	check(t,st.schema(&s,`INSERT INTO swimmers VALUES ('p','d','p','Example');
		INSERT INTO enrollments VALUES ('p','c','p','Splash1',1);
		INSERT INTO lessons VALUES ('l','c','2026-01-01')`))
	id,e1 := assessment.new_attempt(&s,"p","l","Splash1:1")
	check(t,e1)
	_,err = assessment.submit(&s,id)
	check(t,err)
	check(t,st.close(&s))
	s,err = st.open(path,&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	first,e2 := feedback(&s,"p")
	if !testing.expect(t,e2=="" && len(first)==1,e2) { return }
	testing.expect(t,len(first[0].remaining)>0 && first[0].version==b.current.version)
	for _ in 0..<3 {
		id,err = assessment.new_attempt(&s,"p","l","Splash1:1")
		check(t,err)
		for sub in c.skill(&b.current,"Splash1:1").subskills {
			check(t,assessment.mark(&s,id,sub.id,"successful"))
		}
		_,err = assessment.submit(&s,id)
		check(t,err)
	}
	passed,e3 := completed_feedback(&s,"p")
	if !testing.expect(t,e3=="" && len(passed)==1,e3) { return }
	testing.expect(t,passed[0].assessed==4 && passed[0].successes==3 && len(passed[0].remaining)==0 && len(passed[0].missed_subskills)>0)
}
