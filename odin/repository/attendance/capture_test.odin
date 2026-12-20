package attendance

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:time"
import c "../../curriculum"
import "../classes"
import st "../store"

check :: proc(t: ^testing.T,err: string) { testing.expect(t,err=="",err) }

// Each enrollment is bound to a canonical identity. Eight lessons and 128
// swimmers give 1,024 queued records, all on a real FULL-synchronous WAL.
linked_roster :: proc(t: ^testing.T,path: string) -> st.Store {
	b := new(c.Bundle)
	if !testing.expect(t,c.init(b)) { return {} }
	s,err := st.open(path,b)
	if !testing.expect(t,err=="",err) { return {} }
	check(t,st.begin(&s))
	check(t,st.exec(&s,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version))
	check(t,st.schema(&s,`WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<128)
		INSERT INTO swimmers SELECT 'p'||i,'d','p'||i,'Example '||i FROM n;
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',1 FROM swimmers;
		WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<8)
		INSERT INTO lessons SELECT 'l'||i,'c','2026-01-0'||i FROM n;
		INSERT INTO sync_config VALUES (1,'{"SessionID":"S","DatasetID":"A&B"}');
		INSERT INTO sync_mapping SELECT id,'C',id FROM swimmers;
		INSERT INTO sync_scope VALUES ('c');
		INSERT INTO attendance SELECT l.id,e.id,'absent','1' FROM lessons l CROSS JOIN enrollments e`))
	check(t,st.commit(&s))
	r,e := st.one(&s,"SELECT count(*) n FROM sync_outbox")
	check(t,e)
	testing.expect(t,st.num(r,"n")==1024)
	return s
}

@(test)
attendance_capture_equivalence :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","capture",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := linked_roster(t,fmt.aprintf("%s/db",dir))
	if s.db==nil { return }
	defer st.close(&s)
	key :: "attendance:p1:2026-01-01"
	check(t,st.exec(&s,"UPDATE sync_state SET revision=7 WHERE record_id=?",key))
	check(t,set_attendance(&s,"p1","l1","present"))
	initial,err := st.one(&s,"SELECT * FROM sync_outbox WHERE record_id=?",key)
	check(t,err)
	head := st.str(initial,"operation_id")
	testing.expect(t,strings.contains(st.str(initial,"body"),`"datasetId":"A\u0026B"`))
	testing.expect(t,strings.contains(st.str(initial,"body"),`"baseRevision":7`))
	check(t,st.exec(&s,"UPDATE sync_outbox SET frozen=1 WHERE operation_id=?",head))
	check(t,set_attendance(&s,"p1","l1","absent"))
	// Simulate a deletion that has yet to reach the server, then re-mark it.
	check(t,st.begin(&s))
	check(t,st.exec(&s,"DELETE FROM attendance WHERE lesson_id='l1' AND enrollment_id='p1'"))
	check(t,st.commit(&s))
	check(t,set_attendance(&s,"p1","l1","unmarked"))
	check(t,set_attendance(&s,"p1","l1","unmarked"))
	q,qe := st.rows(&s,"SELECT * FROM sync_outbox WHERE record_id=? ORDER BY seq",key)
	check(t,qe)
	if !testing.expect(t,len(q)==2) { return }
	testing.expect(t,st.str(q[0],"operation_id")==head && st.str(q[0],"body")==st.str(initial,"body"))
	testing.expect(t,strings.contains(st.str(q[1],"body"),`"status":"unmarked"`))
	testing.expect(t,strings.contains(st.str(q[1],"body"),`"baseRevision":7`))
	// The full reconciler must find nothing left to stage, including on the
	// other 1,023 records. The trigger catches even a coalesced replacement.
	check(t,st.exec(&s,"CREATE TRIGGER reject BEFORE INSERT ON sync_outbox BEGIN SELECT RAISE(ABORT,'unexpected operation'); END"))
	check(t,st.begin(&s))
	check(t,st.commit(&s))
}

@(test)
linked_roster_performance :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","measure",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	s := linked_roster(t,fmt.aprintf("%s/db",dir))
	if s.db==nil { return }
	defer st.close(&s)
	pragma,err := st.one(&s,"PRAGMA synchronous")
	check(t,err)
	testing.expect(t,st.num(pragma,"synchronous")==2)
	// Alternate order each round. The control performs the same validation,
	// attendance SQL, and durable commit with the original full reconciliation.
	samples: [2][20]i64
	for i in 0..<22 {
		for j in 0..<2 {
			mode := (i+j)%2
			status := "present" if j==0 else "absent"
			start := time.tick_now()
			if mode==0 {
				err = set_attendance(&s,"p1","l1",status)
			} else {
				err = st.begin(&s)
				if err=="" { _,err = classes.check_lesson(&s,"p1","l1") }
				if err=="" { err = st.exec(&s,"INSERT OR REPLACE INTO attendance VALUES (?,?,?,?)","l1","p1",status,st.now()) }
				if err=="" { err = st.commit(&s) }
			}
			elapsed := i64(time.tick_since(start))
			if !testing.expect(t,err=="",err) { return }
			if i>=2 { samples[mode][i-2] = elapsed }
		}
	}
	for &series,i in samples {
		slice.sort(series[:])
		fmt.printf("Linked attendance, 1024 records, %s (20 samples) p50=%d us p95=%d us\n",
			"targeted" if i==0 else "full",series[9]/1000,series[18]/1000)
	}
}
