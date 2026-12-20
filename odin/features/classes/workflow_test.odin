package feature_classes

import "core:fmt"
import "core:os"
import "core:testing"
import "../../app"
import "../../curriculum"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/assessment"
import marks "../../repository/attendance"
import attendance "../attendance"
import feedback "../feedback"
import "../lessonplan"

tap :: proc(v: ^app.View,x,y: f32,delay: u64=30) {
	app.handle(v,{kind=.Down,x=x,y=y},v.now+150)
	app.handle(v,{kind=.Up,x=x,y=y},v.now+delay)
}

@(test)
lesson_workflow :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	dir,e:=os.make_directory_temp("","lesson-workflow",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	b: curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,err:=store.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer store.close(&db)
	check :: proc(t: ^testing.T,err: string) { testing.expect(t,err=="",err) }
	check(t,store.exec(&db,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version))
	check(t,store.schema(&db,`INSERT INTO swimmers VALUES ('p','d','p','Alex'),('i','d','i','Former');
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',id!='i' FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2099-09-04');
		INSERT INTO lesson_plans VALUES ('l','{"date":"2099-09-04","curriculumLevel":"Splash1","rows":[{"skill":"Kick","skillId":"Splash1:6","duration":3},{"skill":"Untimed"}]}')`))
	n:=new(nav.Controller)
	if !testing.expect(t,nav.init(n,"2099-09-04")) { return }
	defer nav.destroy(n)
	c: Component
	a: attendance.Component
	p: lessonplan.Component
	f: feedback.Component
	init(&c,n,&db)
	attendance.init(&a,n,&db)
	lessonplan.init(&p,n,&db)
	feedback.init(&f,n,&db)
	logged_out,started:=false,false
	c.owner=&logged_out
	c.logout=proc(o: rawptr) { (^bool)(o)^=true }
	p.owner=&started
	p.start=proc(o: rawptr,skill,level,version: string) -> string {
		(^bool)(o)^=skill=="Splash1:6b" && level=="Splash1" && version!=""
		return ""
	}
	check(t,nav.refresh(n))
	v:=new(app.View)
	app.mount(v,nav.presenter(n),0,{select_row=nav.choose,subscribe_edits=nav.listen_edits})
	defer app.close(v)
	tap(v,915,30)
	if !testing.expect(t,n.state.screen=="dates" && len(n.state.rows)==1) { return }
	testing.expect(t,n.state.rows[0].label=="Friday, Sep 04, 2099",n.state.rows[0].label)
	tap(v,920,75)
	tap(v,105,75)
	tap(v,771,208)
	if !testing.expect(t,n.state.screen=="classes") { return }
	tap(v,280,148)
	tap(v,280,193)
	if !testing.expect(t,n.state.screen=="attendance" && len(n.state.rows)==1) { return }
	testing.expect(t,n.state.rows[0].status=="unmarked")
	if !testing.expect(t,nav.enable_async_saves(n,&db)) { return }
	for status in ([3]string{"present","absent","present"}) {
		tap(v,285,127)
		testing.expect(t,n.state.rows[0].status==status)
		updated:=false
		for item in v.plan.items[:v.plan.count] {
			if item.id=="p" { updated=item.label==n.state.rows[0].label && item.style.fill==n.state.rows[0].fill }
		}
		testing.expect(t,updated)
	}
	tap(v,30,151)
	nav.drain_saves(n)
	result,problem:=marks.attendance_for(&db,"l")
	testing.expect(t,problem=="" && result["p"]=="present" && n.state.screen=="class",problem)
	tap(v,700,150)
	tap(v,280,125)
	if !testing.expect(t,n.state.screen=="lesson_plan_detail",n.state.notice) { return }
	tap(v,500,510)
	tap(v,500,550)
	testing.expect(t,started)
	started=false
	tap(v,180,220)
	tap(v,500,550)
	testing.expect(t,!started)
	tap(v,30,150)
	tap(v,30,150)
	id,issue:=assessment.new_attempt(&db,"p","l","Splash1:1")
	check(t,issue)
	_,err=assessment.submit(&db,id)
	check(t,err)
	tap(v,700,420)
	if !testing.expect(t,n.state.screen=="feedback_swimmers" && len(n.state.rows)==2,n.state.notice) { return }
	tap(v,160,70)
	testing.expect(t,nav.frame(n).person=="i")
	tap(v,160,22)
	tap(v,730,70)
	testing.expect(t,f.complete)
	tap(v,470,70)
	tap(v,765,300)
	testing.expect(t,n.state.screen=="feedback_subskills" && len(n.state.rows)>0,n.state.screen)
	tap(v,30,150)
	tap(v,30,150)
	tap(v,30,150)
	tap(v,280,148,5010)
	testing.expect(t,n.state.compose_overlay!=nil)
	tap(v,360,400)
	testing.expect(t,n.state.compose_overlay==nil)
	tap(v,30,300)
	testing.expect(t,n.state.compose_overlay!=nil && !logged_out)
	tap(v,620,340)
	testing.expect(t,logged_out)
}
