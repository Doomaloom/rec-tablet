package feature_feedback

import "../../domain"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/classes"
import repo "../../repository/feedback"
import "../../platform/sdl"
import "../../shared/ui/layout"
import "swimmerpicker"
import "skillsummary"
import "skilldetail"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	complete: bool,
	roster_page: int,
}

View :: struct {
	c: ^Component,
	snapshot: skillsummary.Snapshot,
	pressed,control: int,
}

init :: proc(c: ^Component,n: ^nav.Controller,db: ^store.Store) {
	c^={n=n,db=db}
	nav.register(n,{owner=c,build=build,select_row=select_row,header=header},.Feedback_Swimmers,.Feedback,.Feedback_Detail,.Feedback_Subskills)
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	f := nav.frame(c.n)
	state := nav.initial_state(c.n)
	course,err := classes.get_course(c.db,f.course)
	if err!="" { return {},err }
	person: domain.Enrollment
	if f.screen==.Feedback_Swimmers {
		people,e := classes.list_roster(c.db,f.course)
		if e!="" { return {},e }
		if len(people)>0 {
			if f.person=="" { c.roster_page=0 }
			person=people[0]
			for p in people { if p.id==f.person { person=p; break } }
			f.person=nav.frame_store(c.n,person.id)
		}
		swimmerpicker.configure(&state,people,f.person)
		c.roster_page=clamp(c.roster_page,0,swimmerpicker.page_count(&state)-1)
		if len(people)==0 { return state,"" }
	} else {
		state.primary_info=course.name
		person,err=classes.get_enrollment(c.db,f.person)
		if err!="" { return {},err }
	}
	// The sidebar shows names only. Read skill history for the selected swimmer.
	read := repo.feedback
	if c.complete && (f.screen==.Feedback_Swimmers || f.screen==.Feedback_Subskills) { read=repo.completed_feedback }
	entries,e := read(c.db,f.person)
	if e!="" { return {},e }
	state.owner=c.n
	#partial switch f.screen {
	case .Feedback_Swimmers:
		state.page_size=2
		state.page_count=max(1,(len(entries)+1)/2)
		state.page=clamp(f.page,0,state.page_count-1)
		f.page=state.page
		v:=new(View)
		v.c,v.snapshot=c,skillsummary.prepare(&state,person,entries,c.complete)
		state.owner,state.compose_body,state.handle_body=v,compose,handle
	case .Feedback:
		nav.paginate(c.n,&state,skillsummary.configure(&state,person,entries))
	case .Feedback_Detail:
		nav.paginate(c.n,&state,skilldetail.configure(&state,person,entries,f))
		if len(state.rows)>0 { state.compose_body=skilldetail.compose }
	case .Feedback_Subskills:
		nav.paginate(c.n,&state,subskills(&state,person,entries,f))
		if len(state.rows)>0 { state.compose_body=compose_subskills }
	}
	return state,""
}

select_row :: proc(owner: rawptr,id: string) -> string {
	n := (^Component)(owner).n
	f := nav.frame(n)
	if f.screen==.Feedback_Swimmers {
		f.person,f.page=id,0
	} else if f.screen==.Feedback {
		for row in n.state.rows {
			if row.id==id {
				next:=nav.push(n,.Feedback_Detail)
				next.skill,next.version=id,(^domain.Feedback)(row.data).version
				break
			}
		}
	}
	return ""
}

header :: proc(owner: rawptr) -> string {
	n := (^Component)(owner).n
	if nav.frame(n).screen==.Feedback_Detail { nav.push(n,.Attempts) }
	return ""
}

compose :: proc(owner: rawptr,s: layout.Surface) {
	v := (^View)(owner)
	swimmerpicker.draw(&v.c.n.state,s,v.c.roster_page,v.pressed)
	skillsummary.draw(s,&v.snapshot,v.pressed)
}

activate :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	n := v.c.n
	if v.control<2 {
		v.c.complete=v.control==1
		nav.frame(n).page=0
		return ""
	}
	entry:=v.snapshot.entries[v.control/2-1]
	f:=nav.push(n,v.control%2==0 ? .Attempts : .Feedback_Subskills)
	f.person,f.skill,f.version,f.level=v.snapshot.person.id,entry.skill.id,entry.version,v.snapshot.person.level
	return ""
}

handle :: proc(owner: rawptr,e: sdl.Event,now: u64) -> bool {
	v := (^View)(owner)
	n := v.c.n
	hit:=swimmerpicker.hit(&n.state,v.c.roster_page,e.x,e.y)
	for i in 0..<2+2*len(v.snapshot.entries) {
		if layout.contains(skillsummary.bounds(v.snapshot.right,i),e.x,e.y) { hit = -1-i; break }
	}
	#partial switch e.kind {
	case .Down: v.pressed=hit; return hit!=0
	case .Move,.Up:
		if v.pressed==0 { return false }
		if hit!=v.pressed { v.pressed=0; return true }
		if e.kind==.Up {
			v.pressed=0
			if hit==swimmerpicker.Previous || hit==swimmerpicker.Next {
				v.c.roster_page += hit==swimmerpicker.Next ? 1 : -1
			} else if hit>0 { nav.select_row(n,n.state.rows[hit-1].id) } else {
				v.control = -1-hit
				nav.run(n,activate,v)
			}
		}
		return true
	}
	return false
}
