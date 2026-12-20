package attendance

import "core:fmt"
import "core:os"
import "core:testing"
import c "../../curriculum"
import st "../store"

@(test)
attendance_transaction :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "attendance",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := st.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }
	check(t,st.exec(&s,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version))
	check(t,st.schema(&s,`INSERT INTO swimmers VALUES ('p','d','p','Present'),('a','d','a','Absent'),('u','d','u','Unchecked'),('i','d','i','Inactive');
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',id!='i' FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2026-01-01');
		INSERT INTO sync_config VALUES (1,'{"SessionID":"S","DatasetID":"D"}');
		INSERT INTO sync_mapping SELECT id,'C',id FROM swimmers;
		INSERT INTO sync_scope VALUES ('c')`))
	testing.expect(t,set_attendance(&s,"p","l","invalid")!="")
	check(t,set_attendance(&s,"p","l","absent"))
	check(t,set_attendance(&s,"p","l","present"))
	check(t,set_attendance(&s,"u","l","unmarked"))
	check(t,mark_past_attendance_absent(&s,"l","2026-01-01"))
	today,e1 := attendance_for(&s,"l")
	check(t,e1)
	testing.expect(t,len(today)==2 && today["u"]=="unmarked")
	check(t,mark_past_attendance_absent(&s,"l","2026-01-02"))
	past,e2 := attendance_for(&s,"l")
	check(t,e2)
	testing.expect(t,len(past)==3 && past["p"]=="present" && past["u"]=="absent" && past["a"]=="absent")
	q,e3 := st.rows(&s,"SELECT * FROM sync_outbox")
	check(t,e3)
	testing.expect(t,len(q)==3)
	check(t,st.exec(&s,"CREATE TRIGGER reject BEFORE INSERT ON sync_outbox BEGIN SELECT RAISE(ABORT,'blocked'); END"))
	testing.expect(t,set_attendance(&s,"p","l","absent")=="blocked")
	marks,e4 := attendance_for(&s,"l")
	check(t,e4)
	testing.expect(t,marks["p"]=="present")
	q,err = st.rows(&s,"SELECT * FROM sync_outbox")
	check(t,err)
	testing.expect(t,len(q)==3)
}
