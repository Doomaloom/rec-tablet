package assessment

import "core:fmt"
import "core:os"
import "core:testing"
import c "../../curriculum"
import d "../../domain"
import st "../store"

check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }

@(test)
drafts_corrections_and_heats :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "assessment",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := st.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	check(t,st.exec(&s,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version))
	check(t,st.schema(&s,`INSERT INTO swimmers VALUES ('p','d','p','Example'),('q','d','q','Other'),('i','d','i','Inactive');
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',id!='i' FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2026-01-01')`))
	key :: "Splash1:1"
	people := []string{"p","q"}
	_,inactive := open_multi_attempts(&s,[]string{"p","i"},"l",key)
	testing.expect(t,inactive!="")
	_,missing := st.one(&s,"SELECT * FROM attempts")
	testing.expect(t,missing==st.NOT_FOUND)
	id,e1 := new_attempt(&s,"p","l",key)
	check(t,e1)
	check(t,mark(&s,id,"Splash1:1:1","successful"))
	items,e2 := open_multi_attempts(&s,people,"l",key)
	if !testing.expect(t,e2=="" && len(items)==2,e2) { return }
	testing.expect(t,!items[0].created && items[1].created && items[0].attempt_id==id)
	replacement: map[string]string
	replacement["Splash1:1:1"] = "unmarked"
	check(t,replace_draft_answers(&s,id,replacement))
	check(t,discard_multi_attempts(&s,items))
	marks,e3 := draft(&s,id)
	check(t,e3)
	testing.expect(t,marks["Splash1:1:1"]=="successful")
	_,gone := st.get_attempt(&s,items[1].attempt_id)
	testing.expect(t,gone==st.NOT_FOUND)
	items,err = open_multi_attempts(&s,people,"l",key)
	check(t,err)
	testing.expect(t,submit_attempts(&s,[]string{id,id})!="")
	_,err = draft(&s,id)
	check(t,err)
	check(t,submit_attempts(&s,[]string{id,items[1].attempt_id}))
	testing.expect(t,discard_attempt(&s,id)==st.NOT_FOUND)
	check(t,edit_attempt(&s,id))
	check(t,mark(&s,id,"Splash1:1:2","successful"))
	before,e4 := progress(&s,"p",key,b.current.version)
	check(t,e4)
	testing.expect(t,before.assessed==1 && before.successes==0)
	passed,e5 := submit(&s,id)
	check(t,e5)
	testing.expect(t,passed)
	rev,e6 := st.one(&s,"SELECT json_extract(answers,'$.\"Splash1:1:2\"') mark FROM revisions WHERE attempt_id=?",id)
	check(t,e6)
	testing.expect(t,st.str(rev,"mark")=="not_yet")
	check(t,remove_latest_success(&s,"p",key,b.current.version))
	testing.expect(t,remove_latest_success(&s,"p",key,b.current.version)==st.NOT_FOUND)
	// Leave the prior submission unmapped until now. A full scan would
	// enqueue that result, proving that draft work really stayed local.
	check(t,st.schema(&s,`UPDATE enrollments SET level='Splash7';
		INSERT INTO sync_config VALUES (1,'{"SessionID":"S","DatasetID":"D"}');
		INSERT INTO sync_mapping SELECT id,'C',id FROM swimmers;
		INSERT INTO sync_scope VALUES ('c')`))
	heat,e7 := new_timed_heat(&s,people,"l","Splash7:10",2)
	if !testing.expect(t,e7=="" && len(heat)==2,e7) { return }
	ids := []string{heat[0].attempt_id,heat[1].attempt_id}
	for i in 1..=3 {
		n,lap_err := record_timed_lap(&s,ids[0])
		check(t,lap_err)
		testing.expect(t,n==min(i,2))
	}
	check(t,st.exec(&s,"UPDATE timed_attempts SET laps_completed=5 WHERE attempt_id=?",ids[0]))
	over,over_err := record_timed_lap(&s,ids[0])
	check(t,over_err)
	testing.expect(t,over==5)
	check(t,reset_timed_heat(&s,ids))
	_,empty := st.one(&s,"SELECT 1 FROM sync_outbox")
	testing.expect(t,empty==st.NOT_FOUND)
	results := []d.Timed_Result{{ids[0],2,2,1234,true},{ids[1],3,1,4567,false}}
	testing.expect(t,save_timed_heat(&s,results)==st.NOT_FOUND)
	results[1].laps_required = 2
	check(t,save_timed_heat(&s,results))
	testing.expect(t,discard_timed_heat(&s,ids)==st.NOT_FOUND)
	// A change to a submitted heat must still advance the queued payload.
	_,err = record_timed_lap(&s,ids[1])
	check(t,err)
	lap_sql :: "SELECT json_extract(body,'$.payload.timed.lapsCompleted') n FROM sync_outbox WHERE record_id=?"
	lap,lap_status := st.one(&s,lap_sql,ids[1])
	check(t,lap_status)
	testing.expect(t,st.num(lap,"n")==2)
	check(t,reset_timed_heat(&s,ids))
	lap,err = st.one(&s,lap_sql,ids[1])
	check(t,err)
	testing.expect(t,st.num(lap,"n")==0)
	check(t,reset_class_progress(&s,"c"))
	for table in ([]string{"attempts","timed_attempts","revisions","results","drafts"}) {
		_,status := st.one(&s,fmt.aprintf("SELECT * FROM %s",table))
		testing.expect(t,status==st.NOT_FOUND)
	}
}
