package feature_assessment

import "core:fmt"
import nav "../../navigation"
import "../../contracts"
import "../../curriculum"
import "../../repository/classes"
import "../../repository/store"
import repo "../../repository/assessment"
import "../../shared/ui/theme"

attempts :: proc(v: ^View,s: ^nav.State,version: string) -> string {
	c := v.c
	f := nav.frame(c.n)
	p,e := classes.get_enrollment(c.db,f.person)
	if e != "" { return e }
	k,err := store.skill(c.db,version,f.skill)
	if err != "" { return err }
	progress,problem := repo.progress(c.db,p.id,k.id,version)
	if problem != "" { return problem }
	list,result := store.list_attempts(c.db,p.id,k.id,version)
	if result != "" { return result }
	s.title,s.primary_info,s.progress = p.name,k.name,nav.progress_text(progress)
	rows := make([]nav.Row,len(list))
	for a,i in list {
		label := a.success ? "Successful" : "Not yet successful"
		if a.submitted_at == nil { label = "Unfinished attempt" }
		else if a.editing { label = fmt.aprintf("%s · Edit not saved",label) }
		if a.curriculum_version != version { label = fmt.aprintf("%s · Earlier curriculum",label) }
		clock := a.created_at
		if len(clock)>=19 { clock = clock[11:19] }
		rows[i] = {id=a.id,label=fmt.aprintf("%s · %s UTC",label,clock)}
	}
	s.empty = "No attempts recorded for this skill."
	s.compose_body,s.handle_body = nil,nil
	nav.paginate(c.n,s,rows)
	return ""
}

correct :: proc(c: ^Component,id: string) -> string {
	if e := repo.edit_attempt(c.db,id); e != "" { return e }
	f := nav.push(c.n,.Assessment)
	f.attempt,f.review = id,true
	return ""
}

open_person :: proc(c: ^Component,id: string,replace: bool) -> string {
	f := nav.frame(c.n)
	progress,e := repo.progress(c.db,id,f.skill,f.version)
	if e != "" || progress.complete { return e }
	a,err := repo.new_attempt(c.db,id,f.lesson,f.skill)
	if err != "" { return err }
	if !replace { f = nav.push(c.n,.Assessment) }
	f.person,f.attempt,f.page,f.review = id,a,0,false
	return ""
}

individual :: proc(v: ^View,s: ^nav.State) -> string {
	c := v.c
	f := nav.frame(c.n)
	a,e := store.get_attempt(c.db,f.attempt)
	if e != "" { return e }
	p,err := classes.get_enrollment(c.db,a.enrollment_id)
	if err != "" { return err }
	k,problem := store.skill(c.db,a.curriculum_version,a.skill_id)
	if problem != "" { return problem }
	answers,result := repo.draft(c.db,f.attempt)
	if result != "" { return result }
	s.title = p.name
	split_title(s,p.name,k.name)
	if contracts.wrapped_height(k.name,450,16)>contracts.Split_Header_Height {
		s.split_header.right = curriculum.compact_title(c.db.bundle,k)
		s.primary_info = fmt.aprintf("%s. %s",k.number,k.name)
		s.primary_info_font_size = 16
	}
	if f.review {
		s.footer_action,s.can_submit = "Save correction",len(answers)==len(k.subskills)
		checklist(v,s,contracts.body_rect(s),k,answers)
		return ""
	}
	save_rails(s)
	people,roster_error := eligible(c,p.level)
	if roster_error != "" { return roster_error }
	rows := make([]nav.Row,len(people))
	for person,i in people {
		rows[i],err = progress_row(c,person,k.id,a.curriculum_version)
		if err != "" { return err }
		if person.id == p.id { rows[i].selected,rows[i].fill = true,theme.Green }
	}
	s.tick_body,s.body_deadline_ms = tick_hold,&v.hold_until
	left,right := split(contracts.body_rect(s),0.28)
	grid(v,left,rows,1,6,&c.roster_page,.Person)
	checklist(v,s,right,k,answers)
	return ""
}

finish_single :: proc(c: ^Component,save: bool) -> string {
	f := nav.frame(c.n)
	err: string
	if save {
		if f.review && !c.n.state.can_submit { return "" }
		_,err = repo.submit(c.db,f.attempt)
	} else if !f.review { err = repo.discard_attempt(c.db,f.attempt) }
	if err == "" { nav.saved(c.n); nav.pop(c.n) }
	return err
}
