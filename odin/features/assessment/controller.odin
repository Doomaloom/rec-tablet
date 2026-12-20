package feature_assessment

import "core:mem/virtual"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/classes"
import "../../curriculum"
import "../../domain"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	selected: string,
	session: virtual.Arena,
	ready: bool,
	roster_page: int,
	class: []domain.Multi_Attempt,
	multi: Multi,
	heat: Heat,
	now: proc() -> u64,
}

init :: proc(c: ^Component,n: ^nav.Controller,db: ^store.Store) {
	c^ = {n=n,db=db}
	n.store = db
	nav.register(n,{owner=c,build=build,select_row=select_row,submit=submit,prepare=prepare,mark=mark},
		.Skills,.Skill_Swimmers,.Assessment,.Attempts,.Class_Assessment,
		.Multi_Group_Count,.Multi_Selection,.Multi_Assessment,.Multi_Student,.Timed_Laps,.Timed_Heat)
}

destroy :: proc(c: ^Component) {
	if c.ready { virtual.arena_destroy(&c.session); c.ready = false }
}

// Mode data spans navigation builds, but is released together on the next session.
begin_session :: proc(c: ^Component) -> string {
	if c.ready { virtual.arena_free_all(&c.session) }
	else if virtual.arena_init_growing(&c.session,1<<18) != nil { return "Assessment memory unavailable" }
	c.ready,c.roster_page,c.class,c.multi,c.heat = true,0,nil,{},{}
	return ""
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	v := new(View)
	v.c = c
	s := nav.initial_state(c.n)
	s.owner,s.compose_body,s.handle_body = v,draw,handle
	f := nav.frame(c.n)
	course,err := classes.get_course(c.db,f.course)
	if err != "" { return {},err }
	version := f.version == "" ? course.curriculum_version : f.version
	#partial switch f.screen {
	case .Skills: err = skills(v,&s,course.curriculum_version)
	case .Attempts: err = attempts(v,&s,version)
	case .Assessment: err = individual(v,&s)
	case .Class_Assessment: err = class_screen(v,&s)
	case .Multi_Group_Count,.Multi_Selection,.Multi_Assessment,.Multi_Student: err = multi_screen(v,&s)
	case .Timed_Heat: err = heat_screen(v,&s)
	case .Timed_Laps,.Skill_Swimmers:
		if curriculum.is_timed_skill(f.skill) { err = setup_heat(v,&s,version) }
		else { err = swimmers(v,&s,version) }
	case: err = "Unknown assessment route"
	}
	return s,err
}

// Called inside the planner's navigation action.
open_planned_skill :: proc(c: ^Component,skill,level,version: string) -> string {
	if curriculum.is_timed_skill(skill) { return open_swimmers(c,skill,level,version) }
	return open_class(c,skill,level,version)
}

open_swimmers :: proc(c: ^Component,skill,level,version: string) -> string {
	if e := begin_session(c); e != "" { return e }
	f := nav.push(c.n,.Skill_Swimmers)
	f.skill,f.level,f.version = skill,level,version
	return ""
}

select_row :: proc(owner: rawptr,id: string) -> string {
	context.allocator = context.temp_allocator
	c := (^Component)(owner)
	f := nav.frame(c.n)
	#partial switch f.screen {
	case .Skills:
		for row in c.n.state.rows {
			if row.id == id && !row.disabled {
				p := (^nav.Parameters)(row.data)
				c.selected = nav.frame_store(c.n,row.id)
				return open_swimmers(c,id,p.level,p.version)
			}
		}
	case .Skill_Swimmers:
		if curriculum.is_timed_skill(f.skill) { return toggle_heat(c,id) }
		return open_person(c,id,false)
	case .Attempts: return correct(c,id)
	case .Assessment,.Class_Assessment,.Multi_Student: return toggle_mark(c,id)
	case .Multi_Selection: assign(c,id)
	case .Timed_Heat: return record_lap(c,id)
	case:
	}
	return ""
}

submit :: proc(owner: rawptr) -> string {
	context.allocator = context.temp_allocator
	c := (^Component)(owner)
	#partial switch nav.frame(c.n).screen {
	case .Multi_Group_Count: return choose_count(c)
	case .Multi_Selection: return confirm_groups(c)
	case .Assessment,.Multi_Student,.Timed_Heat,.Class_Assessment: return finish(c,true,true)
	case:
	}
	return ""
}

finish :: proc(c: ^Component,save,all: bool) -> string {
	context.allocator = context.temp_allocator
	#partial switch nav.frame(c.n).screen {
	case .Class_Assessment: return finish_class(c,save)
	case .Multi_Assessment: return finish_groups(c,save,all)
	case .Multi_Student: return finish_student(c,save)
	case .Timed_Heat: return finish_heat(c,save)
	case .Assessment: return finish_single(c,save)
	case .Skill_Swimmers,.Timed_Laps: c.heat = {}; nav.pop(c.n)
	case:
	}
	return ""
}
