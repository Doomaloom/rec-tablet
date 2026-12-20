package feature_assessment

import "core:fmt"
import "core:testing"
import "core:os"
import "../../app"
import "../../curriculum"
import "../../domain"
import nav "../../navigation"
import "../../repository/store"
import repo "../../repository/assessment"

ok :: proc(t: ^testing.T,e: string,loc := #caller_location) {
	testing.expect(t,e=="",e,loc=loc)
}

fixture :: proc(t: ^testing.T,run: proc(^testing.T,^Component)) {
	context.allocator = context.temp_allocator
	dir,e := os.make_directory_temp("","assessment-ui",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	b: curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,err := store.open(fmt.aprintf("%s/fixture.db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer store.close(&db)
	ok(t,store.exec(&db,"INSERT INTO courses VALUES ('c','d','c','Pool','Splash1','09:00','A',?)",b.current.version))
	ok(t,store.schema(&db,`INSERT INTO swimmers VALUES ('p','d','p','Alex Smith'),('q','d','q','Alex Smythe'),('z','d','z','Absent Test');
		INSERT INTO enrollments SELECT id,'c',id,'Splash1',1 FROM swimmers;
		INSERT INTO lessons VALUES ('l','c','2026-01-01');
		INSERT INTO attendance VALUES ('l','p','present',''),('l','q','present',''),('l','z','absent','')`))
	n := new(nav.Controller)
	if !testing.expect(t,nav.init(n,"2026-01-01")) { return }
	defer nav.destroy(n)
	c: Component
	init(&c,n,&db)
	defer destroy(&c)
	f := nav.push(n,.Skills)
	f.course,f.lesson = "c","l"
	ok(t,nav.refresh(n))
	run(t,&c)
}

tap :: proc(v: ^app.View,x,y: f32,at: u64) {
	app.handle(v,{kind=.Down,x=x,y=y},at)
	app.handle(v,{kind=.Up,x=x,y=y},at+10)
}

@(test)
class_reference :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		if !testing.expect(t,nav.enable_async_saves(n,c.db)) { return }
		v: app.View
		app.mount(&v,nav.presenter(n),0,{select_row=nav.choose,subscribe_edits=nav.listen_edits})
		defer app.close(&v)
		testing.expect(t,len(n.state.rows)==20 && n.state.rows[0].selected)
		tap(&v,285,81,200)
		if !testing.expect(t,n.state.title=="1. Enter and exit shallow water" && len(c.class)==2,n.state.title) { return }
		old := n.state.owner
		tap(&v,640,196,400)
		testing.expect(t,n.state.rows[0].selected && n.state.owner==old)
		tap(&v,994,449,450)
		nav.drain_saves(n)
		testing.expect(t,n.state.screen=="skills" && !n.state.error,n.state.notice)
		_,e := store.one(c.db,"SELECT * FROM attempts")
		testing.expect(t,e==store.NOT_FOUND)
		tap(&v,285,81,700)
		tap(&v,640,196,900)
		tap(&v,640,196,920)
		tap(&v,640,196,940)
		tap(&v,640,460,960)
		tap(&v,120,80,980)
		nav.drain_saves(n)
		testing.expect(t,n.state.page==1 && !n.state.rows[0].selected)
		tap(&v,994,150,1200)
		nav.drain_saves(n)
		testing.expect(t,n.state.screen=="skills",n.state.notice)
		p,problem := repo.progress(c.db,"p","Splash1:1",c.db.bundle.current.version)
		ok(t,problem)
		testing.expect(t,p.successes==1)
		q,result := repo.progress(c.db,"q","Splash1:1",c.db.bundle.current.version)
		ok(t,result)
		testing.expect(t,q.assessed==1 && q.successes==0)
	})
}

@(test)
individual_review_and_hold :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		ok(t,nav.select_row(n,"Splash1:1"))
		testing.expect(t,len(n.state.rows)==2)
		ok(t,nav.select_row(n,"p"))
		ok(t,nav.select_row(n,"Splash1:1:1"))
		ok(t,nav.select_row(n,"Splash1:1:2"))
		ok(t,n.state.home_rail_action.run(n.state.owner))
		if !testing.expect(t,n.state.rows[0].progress_segments==1) { return }
		f := nav.push(n,.Attempts)
		f.person = "p"
		ok(t,nav.refresh(n))
		id := nav.frame_store(n,n.state.rows[0].id)
		ok(t,nav.select_row(n,id))
		ok(t,nav.select_row(n,"Splash1:1:1"))
		testing.expect(t,n.state.rows[0].status=="not_yet" && n.state.can_submit)
		ok(t,nav.submit(n))
		testing.expect(t,n.state.progress=="0/3 successful attempts")
		ok(t,nav.select_row(n,id))
		ok(t,nav.select_row(n,"Splash1:1:1"))
		ok(t,nav.submit(n))
		ok(t,nav.back(n))
		testing.expect(t,handle(n.state.owner,{kind=.Down,x=170,y=95},100))
		testing.expect(t,!tick_hold(n.state.owner,2099))
		testing.expect(t,tick_hold(n.state.owner,2100))
		testing.expect(t,n.state.rows[0].progress_segments==0 && n.state.screen=="skill_swimmers")
		ok(t,nav.select_row(n,"p"))
		ok(t,n.state.back_rail_action.run(n.state.owner))
		_,err := store.one(c.db,"SELECT * FROM attempts")
		testing.expect(t,err==store.NOT_FOUND)
	})
}

@(test)
multi_restore_and_assign :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		id,e := repo.new_attempt(c.db,"p","l","Splash1:1")
		ok(t,e)
		ok(t,repo.mark(c.db,id,"Splash1:1:2","successful"))
		ok(t,nav.select_row(n,"Splash1:1"))
		ok(t,multi_mode(n.state.owner))
		c.multi.proposed = 2
		ok(t,nav.submit(n))
		ok(t,nav.select_row(n,"p"))
		ok(t,nav.select_row(n,"q"))
		testing.expect(t,!n.state.can_submit)
		c.multi.active = 1
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"q"))
		testing.expect(t,n.state.can_submit)
		ok(t,nav.submit(n))
		if !testing.expect(t,n.state.screen=="multi_assessment",n.state.notice) { return }
		ok(t,edit_student(c,"p",true))
		ok(t,nav.refresh(n))
		testing.expect(t,n.state.rows[0].status=="successful")
		ok(t,discard_group(n.state.owner))
		answers,err := repo.draft(c.db,id)
		ok(t,err)
		testing.expect(t,len(answers)==1 && answers["Splash1:1:2"]=="successful")
		ok(t,edit_student(c,"q",false))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash1:1:2"))
		ok(t,discard_all(n.state.owner))
		testing.expect(t,n.state.rows[0].status=="unmarked")
		ok(t,edit_student(c,"q",false))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash1:1:2"))
		ok(t,save_all(n.state.owner))
		testing.expect(t,n.state.rows[0].status=="not_yet")
		ok(t,save_group(n.state.owner))
		testing.expect(t,n.state.screen=="skill_swimmers")
	})
}

@(test)
heat_results :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		c.now = proc()->u64 { return 900000 }
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash7:10"))
		ok(t,nav.select_row(n,"p"))
		ok(t,nav.select_row(n,"q"))
		enter_digit(c,1)
		ok(t,start_heat(c))
		ok(t,nav.refresh(n))
		testing.expect(t,len(n.state.header_actions)==0)
		ok(t,press(n,.Toggle))
		ok(t,nav.select_row(n,"timed-lap:p"))
		ok(t,press(n,.Reset))
		testing.expect(t,!c.heat.running && c.heat.people[0].laps_completed==0)
		ok(t,press(n,.Toggle))
		c.heat.started -= 180000
		ok(t,nav.select_row(n,"timed-lap:p"))
		ok(t,press(n,.Toggle))
		testing.expect(t,n.state.title=="03:00.0" && n.state.rows[0].status=="successful",n.state.title)
		ok(t,nav.select_row(n,"timed-lap:q"))
		testing.expect(t,c.heat.people[1].laps_completed==0)
		ok(t,press(n,.Toggle))
		c.heat.started -= 1000
		ok(t,nav.select_row(n,"timed-lap:q"))
		testing.expect(t,n.state.rows[1].status=="not_yet")
		ok(t,save_all(n.state.owner))
		testing.expect(t,n.state.screen=="skill_swimmers" && len(c.heat.selection)==0)
		r,e := store.one(c.db,"SELECT count(*) AS n FROM timed_attempts WHERE elapsed_ms IN (180000,181000)")
		ok(t,e)
		testing.expect(t,store.num(r,"n")==2)
		ok(t,nav.select_row(n,"p"))
		enter_digit(c,2)
		ok(t,start_heat(c))
		ok(t,nav.refresh(n))
		ok(t,discard_all(n.state.owner))
		_,err := store.one(c.db,"SELECT * FROM attempts WHERE submitted_at IS NULL")
		testing.expect(t,err==store.NOT_FOUND)
	})
}

@(test)
labels :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	list := []domain.Multi_Attempt{{name="Alex Smith"},{name="alex Smythe"},{name="Zoë Émile"},{name="One"}}
	names := student_labels(list)
	testing.expect(t,names[0]=="Alex Smi" && names[1]=="alex Smy" && names[2]=="Zoë É" && names[3]=="One")
}


press :: proc(n: ^nav.Controller,action: Action) -> string {
	for item in (^View)(n.state.owner).items {
		if item.action==action { return nav.run(n,activate,item) }
	}
	return "Missing action"
}

@(test)
failed_mode_switch :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		ok(t,nav.select_row(n,"Splash1:1"))
		testing.expect(t,len(n.state.header_switch)==3)
		ok(t,multi_mode(n.state.owner))
		c.multi.proposed = 2
		ok(t,store.exec(c.db,"PRAGMA query_only=ON"))
		testing.expect(t,class_mode(n.state.owner)!="")
		ok(t,store.exec(c.db,"PRAGMA query_only=OFF"))
		testing.expect(t,n.state.screen=="multi_group_count" && c.multi.proposed==2)
		nav.dismiss(n)
		ok(t,nav.submit(n))
		testing.expect(t,n.state.screen=="multi_selection" && len(c.multi.groups)==2)
	})
}

@(test)
long_titles :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		for level,i in ([2]string{"Splash6","TeenAdult3"}) {
			key := i==0 ? "Splash6:12" : "TeenAdult3:13"
			ok(t,store.exec(c.db,"UPDATE enrollments SET level=?",level))
			ok(t,nav.refresh(n))
			ok(t,nav.select_row(n,key))
			ok(t,nav.select_row(n,"p"))
			k := curriculum.skill(&c.db.bundle.current,key)
			testing.expect(t,n.state.primary_info_font_size==16 && n.state.primary_info==fmt.aprintf("%s. %s",k.number,k.name),key)
			testing.expect(t,n.state.split_header.right==curriculum.compact_title(c.db.bundle,k))
			ok(t,save_all(n.state.owner))
			f := nav.push(n,.Attempts)
			f.person="p"
			ok(t,nav.refresh(n))
			ok(t,nav.select_row(n,n.state.rows[0].id))
			testing.expect(t,n.state.primary_info_font_size==16 && n.state.split_header.right==curriculum.compact_title(c.db.bundle,k))
			ok(t,nav.back(n))
			ok(t,nav.back(n))
			ok(t,nav.back(n))
		}
	})
}

@(test)
mixed_level_pages :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash2A' WHERE id='q'"))
		ok(t,nav.refresh(n))
		if !testing.expect(t,len(n.state.rows)==20 && n.state.page_count>1) { return }
		for control in (^View)(n.state.owner).items { testing.expect(t,control.box.h>=44) }
		ok(t,nav.page(n,1))
		level := curriculum.level(&c.db.bundle.current,"Splash2A")
		last := level.skills[len(level.skills)-1].id
		if !testing.expect(t,n.state.rows[len(n.state.rows)-1].id==last) { return }
		for item in (^View)(n.state.owner).items {
			if item.row.id==last { ok(t,nav.run(n,activate,item)); break }
		}
		if !testing.expect(t,nav.frame(n).skill==last && len(c.class)==1 && c.class[0].person_id=="q") { return }
		ok(t,discard_all(n.state.owner))
		testing.expect(t,n.state.page==1 && n.state.rows[len(n.state.rows)-1].selected)
		ok(t,nav.page(n,-1))
		testing.expect(t,n.state.page==0 && c.selected==last && !n.state.rows[0].selected)
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash1' WHERE id='q'"))
		ok(t,nav.refresh(n))
		testing.expect(t,n.state.page_count==1 && len(n.state.rows)==20 && n.state.rows[0].selected)
	})
}

@(test)
idle_hold_deadline :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		ok(t,nav.select_row(n,"Splash1:1"))
		ok(t,nav.select_row(n,"p"))
		ok(t,nav.select_row(n,"Splash1:1:1"))
		ok(t,nav.select_row(n,"Splash1:1:2"))
		ok(t,save_all(n.state.owner))
		v: app.View
		app.mount(&v,nav.presenter(n),100)
		defer app.close(&v)
		v.dirty=false
		testing.expect(t,app.wait_time(&v,500)==-1)
		app.handle(&v,{kind=.Down,x=170,y=95},500)
		v.dirty=false
		testing.expect(t,app.wait_time(&v,510)==1990)
		app.handle(&v,{kind=.Move,x=0,y=0},600)
		app.handle(&v,{kind=.Up,x=0,y=0},601)
		v.dirty=false
		testing.expect(t,app.wait_time(&v,620)==-1)
		app.handle(&v,{kind=.Down,x=170,y=95},700)
		app.tick(&v,2700)
		v.dirty=false
		testing.expect(t,n.state.rows[0].progress_segments==0 && app.wait_time(&v,2700)==-1)
	})
}

@(test)
queued_heat_finishes :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		c.now = proc()->u64 { return 900000 }
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash7:10"))
		ok(t,nav.select_row(n,"p"))
		ok(t,nav.select_row(n,"q"))
		enter_digit(c,1)
		ok(t,start_heat(c))
		ok(t,nav.refresh(n))
		v: app.View
		app.mount(&v,nav.presenter(n),0)
		defer app.close(&v)
		v.dirty=false
		testing.expect(t,app.wait_time(&v,700000)==-1)
		app.handle(&v,{kind=.Down,x=240,y=120},700010)
		app.handle(&v,{kind=.Up,x=240,y=120,timestamp_ms=700000},700020)
		if !testing.expect(t,c.heat.started==700000 && c.heat.running) { return }
		v.dirty=false
		testing.expect(t,app.wait_time(&v,700020)==100)
		testing.expect(t,elapsed(c,699999)==0)
		// Both releases occurred by the benchmark. The second is dispatched
		// after the first write, long after the benchmark has expired.
		app.handle(&v,{kind=.Down,x=250,y=185},879995)
		app.handle(&v,{kind=.Up,x=250,y=185,timestamp_ms=879999},879999)
		app.handle(&v,{kind=.Down,x=700,y=185},886000)
		app.handle(&v,{kind=.Up,x=700,y=185,timestamp_ms=880000},886001)
		testing.expect(t,c.heat.people[0].elapsed_ms==179999 && c.heat.people[1].elapsed_ms==180000)
		testing.expect(t,n.state.rows[0].status=="successful" && n.state.rows[1].status=="successful")
		app.handle(&v,{kind=.Down,x=240,y=120},888001)
		app.handle(&v,{kind=.Up,x=240,y=120,timestamp_ms=881000},888002)
		v.dirty=false
		testing.expect(t,c.heat.elapsed==181000 && app.wait_time(&v,888003)==-1)
		ok(t,save_all(n.state.owner))
		r,e := store.one(c.db,"SELECT count(*) AS n FROM timed_attempts WHERE elapsed_ms IN (179999,180000)")
		ok(t,e)
		testing.expect(t,store.num(r,"n")==2)
	})
}

@(test)
skill_tap_and_hold :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		v: app.View
		app.mount(&v,nav.presenter(n),0,{select_row=nav.choose})
		defer app.close(&v)
		tap(&v,285,81,200)
		testing.expect(t,n.state.screen=="class_assessment")
		tap(&v,994,449,400)
		testing.expect(t,n.state.screen=="skills")
		app.handle(&v,{kind=.Down,x=285,y=81},600)
		app.tick(&v,2599)
		testing.expect(t,n.state.screen=="skills")
		app.tick(&v,2600)
		app.handle(&v,{kind=.Up,x=285,y=81},2610)
		if !testing.expect(t,n.state.screen=="skill_swimmers" && len(n.state.header_switch)==3) { return }
		testing.expect(t,n.state.header_switch[0].selected && nav.frame(n).skill=="Splash1:1")
		tap(&v,820,24,2800)
		testing.expect(t,n.state.screen=="multi_group_count")
		ok(t,nav.back(n))
		ok(t,nav.back(n))
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
		ok(t,nav.refresh(n))
		for item in (^View)(n.state.owner).items {
			if item.row.id!="Splash7:10" { continue }
			testing.expect(t,item.row.on_hold==nil)
			x,y := item.box.x+8,item.box.y+8
			app.handle(&v,{kind=.Down,x=x,y=y},3100)
			app.tick(&v,5200)
			testing.expect(t,n.state.screen=="skills")
			app.handle(&v,{kind=.Up,x=x,y=y},5210)
			break
		}
		testing.expect(t,n.state.title=="Set Up Timed Heat")
	})
}

@(test)
timed_heat_last_page :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		c.now = proc()->u64 { return 900000 }
		for i in 0..<11 {
			id := fmt.aprintf("extra%d",i)
			ok(t,store.exec(c.db,"INSERT INTO swimmers VALUES (?,'d',?,?)",id,id,id))
			ok(t,store.exec(c.db,"INSERT INTO enrollments VALUES (?,'c',?,'Splash7',1)",id,id))
			ok(t,store.exec(c.db,"INSERT INTO attendance VALUES ('l',?,'present','')",id))
		}
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash7:10"))
		v := (^View)(n.state.owner)
		testing.expect(t,v.timed && !v.live)
		if !testing.expect(t,len(n.state.rows)==13) { return }
		for row in n.state.rows { ok(t,toggle_heat(c,row.id)) }
		for _ in 0..<4 { enter_digit(c,9) }
		c.roster_page = 1
		ok(t,nav.refresh(n))
		v = (^View)(n.state.owner)
		testing.expect(t,c.heat.laps==999 && len(c.heat.selection)==13)
		visible := 0
		for item in v.items {
			if item.action!=.Select { continue }
			visible += 1
			testing.expect(t,item.value==12 && item.row.selected)
		}
		testing.expect(t,visible==1)
		ok(t,press(n,.Start))
		c.heat.page = 1
		ok(t,nav.refresh(n))
		ok(t,press(n,.Toggle))
		v = (^View)(n.state.owner)
		testing.expect(t,v.timed && v.live && c.heat.running && n.state.body_interval_ms==100)
		visible = 0
		for item in v.items {
			if item.action!=.Select { continue }
			visible += 1
			testing.expect(t,item.value==12 && item.row.progress_total==999)
		}
		testing.expect(t,visible==1)
		c.heat.started -= 1500
		ok(t,press(n,.Select))
		ok(t,press(n,.Toggle))
		testing.expect(t,!c.heat.running && n.state.title=="00:01.5")
		ok(t,press(n,.Select))
		testing.expect(t,c.heat.people[12].laps_completed==1 && c.heat.people[0].laps_completed==0)
	})
}

@(test)
class_roster_page_targets :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		for i in 0..<11 {
			id := fmt.aprintf("extra%d",i)
			ok(t,store.exec(c.db,"INSERT INTO swimmers VALUES (?,'d',?,?)",id,id,id))
			ok(t,store.exec(c.db,"INSERT INTO enrollments VALUES (?,'c',?,'Splash1',1)",id,id))
			ok(t,store.exec(c.db,"INSERT INTO attendance VALUES ('l',?,'present','')",id))
		}
		n := c.n
		ok(t,open_planned_skill(c,"Splash1:1","Splash1",c.db.bundle.current.version))
		for page in 0..<2 {
			c.roster_page = page
			ok(t,nav.refresh(n))
			v := (^View)(n.state.owner)
			visible := 0
			for item in v.items {
				if item.action != .Person { continue }
				testing.expect(t,item.value==page*12+visible)
				testing.expect(t,item.box.h>=44 && item.box.w>=44)
				visible += 1
			}
			testing.expect(t,visible==(page==0 ? 12 : 1))
		}
	})
}
