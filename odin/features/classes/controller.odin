package feature_classes

import "core:fmt"
import "../../contracts"
import "../../domain"
import nav "../../navigation"
import "../../repository/store"
import repo "../../repository/classes"
import "../../repository/assessment"
import "classlist"
import "lessonmenu"
import "datepicker"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	sync_notice: string,
	logout: contracts.Callback,
	owner: rawptr,
	month: int,
}

View :: struct {
	c: ^Component,
	calendar: datepicker.Component,
	target: contracts.Row,
	prompt: string,
	pressed: int,
}

Hold :: struct { view: ^View, row: contracts.Row }

init :: proc(c: ^Component,n: ^nav.Controller,db: ^store.Store) {
	c^ = {n=n,db=db}
	nav.register(n,{owner=c,build=build,select_row=select_row,header=header},.Classes,.Dates,.Class)
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	f := nav.frame(c.n)
	state := nav.initial_state(c.n)
	v := new(View)
	v.c = c
	state.owner = v
	rows: []nav.Row
	#partial switch f.screen {
	case .Classes:
		courses,err := repo.list_courses(c.db,c.n.date)
		if err!="" { return {},err }
		dates,e := repo.dates(c.db)
		if e!="" { return {},e }
		rows = classlist.configure(&state,courses,dates,c.n.date)
		state.hold_title = setup
		if c.logout!=nil {
			state.home_rail_action = new(contracts.Rail_Action)
			state.home_rail_action^ = {id="logout",label="Log out",icon=.Logout,run=confirm_logout}
		}
		status,problem := store.one(c.db,"SELECT (SELECT COUNT(*) FROM sync_outbox) pending,(SELECT COUNT(*) FROM sync_review) review")
		if problem!="" { return {},problem }
		pending,review := store.num(status,"pending"),store.num(status,"review")
		state.notice = c.sync_notice
		if pending>0 || review>0 {
			msg := fmt.aprintf("%d results waiting to upload at logout",pending)
			if review>0 { msg = fmt.aprintf("%d results need supervisor review · %d waiting to upload",review,pending) }
			if state.notice!="" { msg = fmt.aprintf("%s · %s",state.notice,msg) }
			state.notice = msg
		}
	case .Dates:
		dates,e := repo.dates(c.db)
		if e!="" { return {},e }
		date,_ := store.one(c.db,"SELECT date('now','localtime') today")
		v.calendar = {owner=c.n,select_date=nav.choose,month=c.month}
		rows = datepicker.configure(&v.calendar,&state,dates,c.n.date,store.str(date,"today"))
		if len(rows)>0 {
			state.owner,state.compose_body,state.handle_body = &v.calendar,datepicker.compose,calendar_event
		}
	case .Class:
		course,err := repo.get_course(c.db,f.course)
		if err!="" { return {},err }
		rows = lessonmenu.configure(&state,course)
	}
	nav.paginate(c.n,&state,rows)
	if f.screen==.Classes {
		for &row in state.rows {
			h := new(Hold)
			h^ = {v,row}
			row.hold_owner,row.on_hold,row.hold_ms = h,confirm_reset,5000
		}
	}
	return state,""
}

select_row :: proc(owner: rawptr,id: string) -> string {
	c := (^Component)(owner)
	n := c.n
	#partial switch nav.frame(n).screen {
	case .Classes:
		for row in n.state.rows {
			if row.id!=id { continue }
			f := nav.push(n,.Class)
			f.course = nav.frame_store(n,id)
			f.lesson = nav.frame_store(n,(^domain.Course)(row.data).lesson_id)
			break
		}
	case .Dates:
		n.date = nav.frame_store(n,id)
		c.month = 0
		nav.reset(n)
	case .Class:
		for route in ([4]nav.Route{.Attendance,.Lesson_Plan,.Skills,.Feedback_Swimmers}) {
			if id==nav.routes[route] { nav.push(n,route); break }
		}
	}
	return ""
}

header :: proc(owner: rawptr) -> string {
	c := (^Component)(owner)
	if nav.frame(c.n).screen==.Classes { c.month=0; nav.push(c.n,.Dates) }
	return ""
}

setup :: proc(owner: rawptr) { nav.open_setup((^View)(owner).c.n) }

reset_progress :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	err := assessment.reset_class_progress(v.c.db,v.target.id)
	if err=="" { nav.saved(v.c.n) }
	return err
}
