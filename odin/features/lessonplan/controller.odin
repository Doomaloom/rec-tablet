package lessonplan

import "core:fmt"
import "core:strings"
import "../../contracts"
import "../../curriculum"
import "../../transfer"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/classes"
import "../../shared/ui/layout"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	start: proc(owner: rawptr,skill,level,version: string) -> string,
	owner: rawptr,
}

View :: struct {
	c: ^Component,
	left,right,details: layout.Rect,
	rows,choices: []nav.Row,
	sections: [dynamic]Section,
	lines: [dynamic]Line,
	measured: bool,
	level,version: string,
	selected,pressed: int,
	enabled: bool,
	scroll,max_scroll,last_y: f32,
}

Section :: struct { value: string, bold: bool }

init :: proc(c: ^Component,n: ^nav.Controller,db: ^store.Store) {
	c^ = {n=n,db=db}
	nav.register(n,{owner=c,build=build,select_row=select_row},.Lesson_Plan,.Lesson_Plan_Detail)
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	state := nav.initial_state(c.n)
	state.title,state.empty = "Lesson Plan","No lesson plan available for this lesson"
	f := nav.frame(c.n)
	course,e := classes.get_course(c.db,f.course)
	if e!="" { return {},e }
	state.primary_info = fmt.aprintf("%s · %s",course.name,course.time)
	state.split_header = new(contracts.Split_Header)
	state.split_header^ = {fmt.aprintf("Lesson Plan · %s",course.level),course.time}
	plan,err := classes.lesson_plan(c.db,f.lesson)
	if err!="" { return {},err }
	if plan==nil || len(plan.rows)==0 { return state,"" }
	rows := make([]nav.Row,len(plan.rows))
	selected: ^transfer.PlannedRow
	for &r,i in plan.rows {
		label := transfer.title(r)
		if label=="" { label="Planned activity" }
		id := fmt.aprintf("%d",i)
		rows[i] = {id=id,label=fmt.aprintf("%d. %s",i+1,label),selected=f.screen==.Lesson_Plan_Detail && f.plan_row==id}
		if rows[i].selected { selected=&r }
	}
	nav.paginate(c.n,&state,rows)
	v := new(View)
	v.c,v.rows,v.left = c,state.rows,contracts.body_rect(&state)
	state.owner,state.compose_body,state.handle_body = v,compose,handle
	if selected==nil { return state,"" }
	v.right = v.left
	v.left.w = (v.left.w-layout.Gap)/3
	v.right.x += v.left.w+layout.Gap
	v.right.w -= v.left.w+layout.Gap
	v.level,v.version = plan.curriculum_level,course.curriculum_version
	catalog,problem := store.catalog_for(c.db,v.version)
	if problem!="" { return {},problem }
	level := curriculum.level(catalog,v.level)
	reason := "This planned activity has no matching marking skill."
	if level!=nil && selected.skill_id!="" {
		skills := curriculum.planned_skills(c.db.bundle,level,selected.skill_id)
		v.choices = make([]nav.Row,len(skills))
		for &skill,i in skills {
			v.choices[i] = {id=skill.id,label=curriculum.compact_title(c.db.bundle,&skill)}
			if skill.id==f.skill { v.selected=i }
		}
		if len(skills)>0 {
			people,issue := classes.list_roster(c.db,f.course)
			if issue!="" { return {},issue }
			reason = "No active swimmers are assigned to this skill’s level."
			for person in people {
				if person.active && person.level==v.level { reason=""; break }
			}
		}
	}
	v.enabled = reason=="" && c.start!=nil
	equipment := "Not specified"
	if len(selected.equipment)>0 { equipment=strings.join(selected.equipment,", ") }
	activity := selected.activity
	if strings.trim_space(activity)=="" { activity="Not specified" }
	sections := []Section{{ "Planned location",true},{selected.location,false},{"Equipment required",true},{equipment,false},
	              {"Duration",true},{fmt.aprintf("%d minutes",selected.duration),false},{"Drills / activities",true},{activity,false}}
	append(&v.sections,..sections)
	// Allocate with this view’s arena, even when measuring on the first paint.
	v.lines = make([dynamic]Line,0,16)
	v.details = v.right
	v.details.h -= 64+layout.Gap
	if reason!="" { append(&v.sections,Section{reason,false}) }
	if len(v.choices)>1 {
		v.details.h -= f32(len(v.choices))*52+layout.Gap
		append(&v.sections,Section{"Choose the component to mark below.",false})
	}
	return state,""
}

select_row :: proc(owner: rawptr,id: string) -> string {
	n := (^Component)(owner).n
	f := nav.frame(n)
	if f.screen==.Lesson_Plan {
		page := f.page
		f = nav.push(n,.Lesson_Plan_Detail)
		f.page = page
	}
	f.plan_row,f.skill = id,""
	return ""
}

choose_component :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	nav.frame(v.c.n).skill = v.choices[v.selected].id
	return ""
}
