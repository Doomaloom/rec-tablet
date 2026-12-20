package feature_feedback

import "core:fmt"
import "core:os"
import "core:testing"
import "../../app"
import "../../curriculum"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/assessment"
import "swimmerpicker"

tap :: proc(v: ^app.View,x,y: f32) {
	app.handle(v,{kind=.Down,x=x,y=y},v.now+160)
	app.handle(v,{kind=.Up,x=x,y=y},v.now+30)
}

@(test)
large_roster :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	dir,e:=os.make_directory_temp("","large-feedback",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	b: curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,err:=store.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer store.close(&db)
	err=store.exec(&db,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version)
	if !testing.expect(t,err=="",err) { return }
	err=store.schema(&db,`WITH RECURSIVE roster(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM roster WHERE i<500)
		INSERT INTO swimmers SELECT printf('%03d',i),'d',printf('%03d',i),printf('Swimmer %03d',i) FROM roster;
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',1 FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2099-09-04')`)
	if !testing.expect(t,err=="",err) { return }
	id,problem:=assessment.new_attempt(&db,"500","l","Splash1:1")
	if !testing.expect(t,problem=="",problem) { return }
	_,err=assessment.submit(&db,id)
	if !testing.expect(t,err=="",err) { return }
	n:=new(nav.Controller)
	if !testing.expect(t,nav.init(n,"2099-09-04")) { return }
	defer nav.destroy(n)
	c: Component
	init(&c,n,&db)
	f:=nav.push(n,.Feedback_Swimmers)
	f.course,f.lesson="c","l"
	if !testing.expect(t,nav.refresh(n)=="" && n.state.row_count==500,n.state.notice) { return }
	v:=new(app.View)
	app.mount(v,nav.presenter(n),0,{select_row=nav.choose})
	defer app.close(v)
	for _ in 0..<45 { tap(v,260,574) }
	testing.expect(t,c.roster_page==45 && f.page==0 && f.person=="001")
	tap(v,150,226)
	testing.expect(t,f.person=="500" && n.state.rows[499].selected)
	tap(v,765,300)
	testing.expect(t,n.state.screen=="feedback_subskills")
	tap(v,30,150)
	testing.expect(t,c.roster_page==45 && f.person=="500" && n.state.rows[499].selected)
	tap(v,95,574)
	testing.expect(t,c.roster_page==44 && f.page==0 && f.person=="500")
	s:=nav.State{rows=n.state.rows[:12]}
	testing.expect(t,swimmerpicker.page_count(&s)==1)
	first,end:=swimmerpicker.visible(&s,0)
	testing.expect(t,first==0 && end==12)
}
