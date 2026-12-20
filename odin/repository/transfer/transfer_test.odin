package repository_transfer

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import c "../../curriculum"
import wire "../../transfer"
import "../assessment"
import "../classes"
import st "../store"

FIXTURES :: "../../../src/workflows/swimming/repository/testdata/decksupervisor/"

check :: proc(t:^testing.T,e:string) { testing.expect(t,e=="",e) }

@(test)
roster_roundtrip :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "roster",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := st.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	initial,e1 := wire.decode_package(#load(FIXTURES+"initial.json"))
	check(t,e1)
	n,e2 := import_package(&s,initial)
	if !testing.expect(t,e2=="" && n==len(initial.courses),e2) { return }
	pair,e3 := st.one(&s,`SELECT e.id,l.id lesson FROM swimmers w JOIN enrollments e ON e.swimmer_id=w.id
		JOIN lessons l ON l.course_id=e.course_id WHERE w.name='Johnny' AND l.date='2026-09-04'`)
	check(t,e3)
	person,lesson := st.str(pair,"id"),st.str(pair,"lesson")
	id,e4 := assessment.new_attempt(&s,person,lesson,"Splash1:1")
	check(t,e4)
	check(t,assessment.mark(&s,id,"Splash1:1:1","successful"))
	for data,i in ([][]byte{#load(FIXTURES+"updated.json"),#load(FIXTURES+"returned.json")}) {
		p,status := wire.decode_package(data)
		check(t,status)
		_,err = import_package(&s,p)
		check(t,err)
		enrollment,read_err := classes.get_enrollment(&s,person)
		check(t,read_err)
		testing.expect(t,enrollment.active==(i==1) && enrollment.name=="Johnny")
		marks,draft_err := assessment.draft(&s,id)
		check(t,draft_err)
		testing.expect(t,marks["Splash1:1:1"]=="successful")
	}
	initial.instructor = "Changed"
	initial.courses[0].swimmers[0].name = "Different"
	_,err = import_package(&s,initial)
	testing.expect(t,err!="")
	name,e5 := st.meta(&s,"instructor")
	check(t,e5)
	testing.expect(t,name=="Alex")
	initial.courses[0].swimmers = nil
	_,err = import_package(&s,initial)
	testing.expect(t,err=="swimmers must be a list with at most 500 entries")
	initial.courses[0].swimmers = make([]wire.SwimmerInput,1)[:0]
	_,err = import_package(&s,initial)
	check(t,err)
	snap,e6 := snapshot(&s)
	check(t,e6)
	testing.expect(t,len(snap.tables)==11 && len(snap.tables["drafts"])==1 && "timed_attempts" not_in snap.tables)
	testing.expect(t,export_file(&s,s.path)!="" && export_file(&s,fmt.aprintf("%s-wal",s.path))!="")
}

@(test)
bound_import :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("", "bound",context.allocator)
	if !testing.expect(t,e == nil) { return }
	defer os.remove_all(dir)
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s,err := st.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer st.close(&s)
	data := `{"package":{"schemaVersion":1,"kind":"rec-tablet-classes","datasetId":"d","instructor":"Teacher",
		"courses":[{"sourceId":"c","name":"Course","level":"splash 1","startTime":"10:00","lessonDates":["2026-01-02"],
		"lessonPlans":[{"date":"2026-01-02","rows":[{"duration":1,"workout":{"laps":3}}]}],
		"swimmers":[{"sourceId":"p","name":"Example"}]}],
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i",
			"courses":[{"sourceId":"c","classId":"C","swimmers":[{"sourceId":"p","enrollmentId":"E"}]}]}},
		"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i","uploadToken":"secret_upload","readToken":"secret_read"}}`
	p,e1 := wire.decode_shared_package(transmute([]byte)data,"https://example.invalid")
	if !testing.expect(t,e1=="",e1) { return }
	_,err = import_package(&s,p)
	if !testing.expect(t,err=="",err) { return }
	testing.expect(t,p.courses[0].level=="splash 1" && p.courses[0].swimmers[0].level==nil)
	r,e2 := st.one(&s,"SELECT * FROM sync_config")
	check(t,e2)
	testing.expect(t,!strings.contains(st.str(r,"body"),"secret_read"))
	g,e3 := grant(&s)
	check(t,e3)
	testing.expect(t,g.instructor_id=="i" && g.upload_token=="secret_upload")
	p.courses[0].lesson_plans = nil
	_,err = import_package(&s,p)
	check(t,err)
	courses,e4 := classes.list_courses(&s,"2026-01-02")
	if !testing.expect(t,e4=="" && len(courses)==1,e4) { return }
	plan,e5 := classes.lesson_plan(&s,courses[0].lesson_id)
	check(t,e5)
	testing.expect(t,plan!=nil && len(plan.rows)==1 && plan.rows[0].workout==`{"laps":3}`)
	p.sync.courses[0].class_id = "changed"
	_,err = import_package(&s,p)
	testing.expect(t,err=="canonical identity cannot change")
	path := fmt.aprintf("%s/results.json",dir)
	check(t,export_file(&s,path))
	raw,status := os.read_entire_file(path,context.allocator)
	testing.expect(t,status==nil && !strings.contains(string(raw),"secret_") && !strings.contains(string(raw),"sync_config"))
	testing.expect(t,strings.contains(string(raw),`"attempts": []`))
}
