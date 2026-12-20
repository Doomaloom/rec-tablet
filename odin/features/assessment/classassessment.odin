package feature_assessment

import "core:fmt"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import "core:mem/virtual"
import nav "../../navigation"
import "../../domain"
import "../../contracts"
import "../../repository/store"
import repo "../../repository/assessment"
import "../../shared/ui/layout"

open_class :: proc(c: ^Component,skill,level,version: string) -> string {
	context.allocator = context.temp_allocator
	people,e := eligible(c,level)
	if e != "" || len(people) == 0 { return e }
	ids := make([]string,len(people))
	for p,i in people { ids[i] = nav.frame_store(c.n,p.id) }
	if !c.ready || nav.frame(c.n).screen == .Skills || nav.frame(c.n).screen == .Lesson_Plan_Detail {
		if err := begin_session(c); err != "" { return err }
	}
	context.allocator = virtual.arena_allocator(&c.session)
	list,err := repo.open_multi_attempts(c.db,ids,nav.frame(c.n).lesson,skill)
	if err != "" { return err }
	c.class,c.roster_page = list,0
	leave_setup(c)
	f := nav.push(c.n,.Class_Assessment)
	f.skill,f.level,f.version = skill,level,version
	return ""
}

student_labels :: proc(people: []domain.Multi_Attempt) -> []string {
	labels := make([]string,len(people))
	names := make([][]rune,len(people))
	for p,i in people {
		parts := strings.fields(p.name)
		if len(parts) == 0 { continue }
		labels[i] = parts[0]
		names[i] = utf8.string_to_runes(strings.join(parts[1:]," "))
	}
	result := make([]string,len(people))
	for name,i in names {
		result[i] = labels[i]
		if len(name) == 0 { continue }
		size := 1
		for other,j in names {
			if i == j || !strings.equal_fold(labels[i],labels[j]) { continue }
			common := 0
			for common < min(len(name),len(other)) && unicode.to_lower(name[common]) == unicode.to_lower(other[common]) { common += 1 }
			size = max(size,min(len(name),common+1))
		}
		result[i] = fmt.aprintf("%s %s",labels[i],utf8.runes_to_string(name[:size]))
	}
	return result
}

class_screen :: proc(v: ^View,s: ^nav.State) -> string {
	c := v.c
	f := nav.frame(c.n)
	if len(c.class) == 0 { return "No pending class attempts" }
	k,e := store.skill(c.db,f.version,f.skill)
	if e != "" { return e }
	f.page = clamp(f.page,0,len(c.class)-1)
	s.page,s.page_count = f.page,len(c.class)
	answers,err := repo.draft(c.db,c.class[f.page].attempt_id)
	if err != "" { return err }
	s.title = fmt.aprintf("%s. %s",k.number,k.name)
	s.header_start_fraction,s.header_title_font_size,s.fit_header = 0.28,22,true
	s.hide_left_rail,s.hide_footer = true,true
	s.right_rail_actions = make([]contracts.Rail_Action,2)
	s.right_rail_actions[0] = save_action("confirm-class","Confirm class")
	s.right_rail_actions[1] = discard_action("cancel-class","Cancel class")
	labels := student_labels(c.class)
	rows := make([]nav.Row,len(c.class))
	for a,i in c.class {
		p,problem := repo.progress(c.db,a.person_id,f.skill,f.version)
		if problem != "" { return problem }
		rows[i] = {id=a.person_id,label=labels[i],selected=i == f.page,success_checks=clamp(p.successes,0,3)}
	}
	b := contracts.body_rect(s)
	b.w -= layout.Content_Inset-b.x
	b.x = layout.Content_Inset
	_,right := split(b,s.header_start_fraction)
	left := layout.Rect{layout.Outer_Margin,layout.Outer_Margin,right.x-layout.Outer_Margin-layout.Gap,b.y+b.h-layout.Outer_Margin}
	grid(v,left,rows,1,12,&c.roster_page,.Person,gap=len(rows)>12 ? 1 : layout.Gap)
	checklist(v,s,right,k,answers,true)
	return ""
}

finish_class :: proc(c: ^Component,save: bool) -> string {
	ids := make([]string,len(c.class))
	for a,i in c.class { ids[i] = a.attempt_id }
	err: string
	if save { err = repo.submit_attempts(c.db,ids) }
	else { err = repo.discard_attempts(c.db,ids) }
	if err == "" { nav.pop(c.n); nav.saved(c.n) }
	return err
}
