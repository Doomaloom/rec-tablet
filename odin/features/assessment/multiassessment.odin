package feature_assessment

import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import nav "../../navigation"
import "../../contracts"
import "../../domain"
import "../../curriculum"
import "../../repository/store"
import "../../repository/classes"
import repo "../../repository/assessment"
import "../../shared/ui/layout"
import "../../shared/ui/theme"

Multi :: struct {
	k: ^curriculum.Skill,
	info: string,
	people: []domain.Enrollment,
	proposed,active,total,group_page,member_page,table_page: int,
	groups: []Group,
	assigned: map[string]int, // 1-based group numbers
	edit: map[string]string,
	student: domain.Multi_Attempt,
}
Group :: struct {number,capacity,count: int,attempts: []domain.Multi_Attempt}

allows_multi :: proc(k: ^curriculum.Skill) -> bool {
	name := strings.to_lower(k.name)
	return len(k.subskills)<=6 && !strings.contains(name,"crawl") && !strings.contains(name,"stroke") && !strings.contains(name,"butterfly")
}

mode_switch :: proc(s: ^nav.State,k: ^curriculum.Skill,multi: bool) {
	count := allows_multi(k) ? 3 : 2
	s.header_switch = make([]contracts.Header_Switch_Option,count)
	s.header_switch[0] = {"Single",!multi,single_mode}
	if count == 3 { s.header_switch[1] = {"Multi",multi,multi_mode} }
	s.header_switch[count-1] = {"Class",false,class_mode}
}

leave_setup :: proc(c: ^Component) {
	for nav.frame(c.n).screen == .Multi_Selection || nav.frame(c.n).screen == .Multi_Group_Count { nav.pop(c.n) }
}
single_mode :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string { leave_setup((^Component)(p)); return "" },c)
}
class_mode :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string {
		a := (^Component)(p)
		f := nav.frame(a.n)
		return open_class(a,f.skill,f.level,f.version)
	},c)
}
multi_mode :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,enter_multi,c)
}
enter_multi :: proc(o: rawptr) -> string {
	c := (^Component)(o)
	f := nav.frame(c.n)
	if f.screen != .Skill_Swimmers { return "" }
	if e := begin_session(c); e != "" { return e }
	context.allocator = virtual.arena_allocator(&c.session)
	k,err := store.skill(c.db,f.version,f.skill)
	if err != "" || !allows_multi(k) { return err }
	course,e := classes.get_course(c.db,f.course)
	if e != "" { return e }
	people,problem := eligible(c,f.level)
	if problem != "" { return problem }
	c.multi = {k=k,info=fmt.aprintf("%s · %s",course.name,course.time),people=people,proposed=1}
	nav.push(c.n,.Multi_Group_Count)
	return ""
}

choose_count :: proc(c: ^Component) -> string {
	m := &c.multi
	count,n := m.proposed,len(m.people)
	if count < 1 || count > n { return "" }
	if count != len(m.groups) {
		context.allocator = virtual.arena_allocator(&c.session)
		m.groups,m.total,m.assigned = make([]Group,count),count,make(map[string]int,n)
		for &g,i in m.groups { g.number,g.capacity = i+1,n/count+int(i<n%count) }
	}
	m.active,m.group_page,m.member_page,c.roster_page = 0,0,0,0
	nav.push(c.n,.Multi_Selection)
	return ""
}

assign :: proc(c: ^Component,id: string) {
	m := &c.multi
	g := &m.groups[m.active]
	for p in m.people {
		if id != p.id { continue }
		if m.assigned[id] == g.number { delete_key(&m.assigned,id); g.count -= 1 }
		else if m.assigned[id] == 0 && g.count<g.capacity { m.assigned[p.id] = g.number; g.count += 1 }
		break
	}
}

confirm_groups :: proc(c: ^Component) -> string {
	m := &c.multi
	if len(m.assigned)!=len(m.people) || len(m.groups)==0 { return "" }
	current,e := eligible(c,nav.frame(c.n).level)
	if e != "" { return e }
	if len(current)!=len(m.people) { return "Attendance changed. Restart group setup." }
	for p in current { if m.assigned[p.id]==0 { return "Attendance changed. Restart group setup." } }
	context.allocator = virtual.arena_allocator(&c.session)
	ids := make([]string,len(m.people))
	for p,i in m.people { ids[i] = p.id }
	list,err := repo.open_multi_attempts(c.db,ids,nav.frame(c.n).lesson,nav.frame(c.n).skill)
	if err != "" { return err }
	for &g in m.groups {
		g.attempts = make([]domain.Multi_Attempt,g.capacity)
		i := 0
		for a in list {
			if m.assigned[a.person_id] == g.number {
				g.attempts[i] = a
				i += 1
			}
		}
	}
	leave_setup(c)
	nav.push(c.n,.Multi_Assessment)
	return ""
}

edit_student :: proc(c: ^Component,id: string,pass: bool) -> string {
	m := &c.multi
	for a in m.groups[nav.frame(c.n).page].attempts {
		if a.person_id != id { continue }
		if pass {
			answers := make(map[string]string)
			for sub in m.k.subskills { answers[sub.id] = "successful" }
			return repo.replace_draft_answers(c.db,a.attempt_id,answers)
		}
		answers,e := repo.draft(c.db,a.attempt_id)
		if e != "" { return e }
		context.allocator = virtual.arena_allocator(&c.session)
		if m.edit == nil { m.edit = make(map[string]string,len(m.k.subskills)) }
		clear(&m.edit)
		for sub in m.k.subskills {
			if value := answers[sub.id]; value!="" { m.edit[sub.id] = nav.frame_store(c.n,value) }
		}
		m.student = a
		f := nav.push(c.n,.Multi_Student)
		f.person,f.attempt = id,a.attempt_id
		break
	}
	return ""
}

finish_student :: proc(c: ^Component,save: bool) -> string {
	m := &c.multi
	if save {
		answers := make(map[string]string)
		for sub in m.k.subskills { answers[sub.id] = m.edit[sub.id]=="successful" ? "successful" : "not_yet" }
		if err := repo.replace_draft_answers(c.db,m.student.attempt_id,answers); err != "" { return err }
	}
	nav.pop(c.n)
	return ""
}

save_group :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string { return finish((^Component)(p),true,false) },c)
}
discard_group :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string { return finish((^Component)(p),false,false) },c)
}

finish_groups :: proc(c: ^Component,save,all: bool) -> string {
	m,f := &c.multi,nav.frame(c.n)
	list: [dynamic]domain.Multi_Attempt
	ids: [dynamic]string
	for group,i in m.groups {
		if !all && i != f.page { continue }
		for a in group.attempts { append(&list,a); append(&ids,a.attempt_id) }
	}
	err: string
	if save { err = repo.submit_attempts(c.db,ids[:]) }
	else { err = repo.discard_multi_attempts(c.db,list[:]) }
	if err != "" { return err }
	if all || len(m.groups)==1 { nav.pop(c.n) }
	else {
		copy(m.groups[f.page:],m.groups[f.page+1:])
		m.groups = m.groups[:len(m.groups)-1]
		f.page = min(f.page,len(m.groups)-1)
		m.table_page = 0
	}
	nav.saved(c.n)
	return ""
}

multi_screen :: proc(v: ^View,s: ^nav.State) -> string {
	c := v.c
	m,f := &c.multi,nav.frame(c.n)
	if m.k == nil { return "Group setup is no longer available" }
	#partial switch f.screen {
	case .Multi_Group_Count: count_screen(v,s)
	case .Multi_Selection: selection_screen(v,s)
	case .Multi_Assessment: return group_screen(v,s)
	case .Multi_Student:
		if m.student.attempt_id != f.attempt { return "No student selected" }
		s.title,s.hide_footer = m.student.name,true
		split_title(s,fmt.aprintf("%s. %s",m.k.number,curriculum.compact_title(c.db.bundle,m.k)),s.title)
		s.primary_info = fmt.aprintf("%s · %s. %s",m.info,m.k.number,m.k.name)
		save_rails(s)
		checklist(v,s,contracts.body_rect(s),m.k,m.edit)
	}
	return ""
}

group_label :: proc(n,size: int) -> string {
	return fmt.aprintf("%d %s of %d",n,n==1 ? "group" : "groups",size)
}

count_screen :: proc(v: ^View,s: ^nav.State) {
	m := &v.c.multi
	count,n := m.proposed,len(m.people)
	s.title,s.hide_footer,s.can_submit = "Number of Groups",true,n>0
	s.primary_info = fmt.aprintf("%s · %s · %d students present",m.info,m.k.name,n)
	mode_switch(s,m.k,true)
	b := contracts.body_rect(s)
	if n==0 { add(v,b,"No students marked present. Take attendance first.",.None); return }
	large := n%count
	s.progress = group_label(count-large,n/count)
	if large>0 { s.progress = fmt.aprintf("%s, %s",group_label(large,n/count+1),s.progress) }
	s.progress_in_body = true
	x,y := b.x+b.w/2,b.y+b.h*0.19
	add(v,{b.x,b.y+b.h*0.04,b.w,36},"Number of groups",.None)
	add(v,{x-80,y,160,104},fmt.aprintf("%d",count),.None,{size=72})
	minus := add(v,{x-184,y+8,88,88},"−",.Count,{size=50,disabled=count<=1})
	plus := add(v,{x+96,y+8,88,88},"+",.Count,{size=50,disabled=count>=n})
	minus.value,plus.value = -1,1
	add(v,{b.x,b.y+b.h*0.52,b.w,b.h*0.25},s.progress,.None)
	add(v,{x-120,b.y+b.h-56,240,56},"Continue",.Choose)
}

back_to_count :: proc(o: rawptr) -> string { return nav.back((^View)(o).c.n) }

selection_screen :: proc(v: ^View,s: ^nav.State) {
	m := &v.c.multi
	g := m.groups[m.active]
	s.title = fmt.aprintf("Assign Group %d of %d",g.number,m.total)
	s.primary_info = fmt.aprintf("%s · %d of %d selected · %s",m.info,g.count,g.capacity,m.k.name)
	s.progress = fmt.aprintf("%d/%d assigned",len(m.assigned),len(m.people))
	s.header_actions = make([]contracts.Header_Action,1)
	s.header_actions[0] = {label="Groups",run=back_to_count}
	s.home_rail_action = new(contracts.Rail_Action)
	s.home_rail_action^ = discard_action("cancel","Cancel setup",single_mode)
	s.footer_action,s.can_submit = "Start marking",len(m.assigned)==len(m.people)
	rows := make([]nav.Row,len(m.people))
	members: [dynamic]nav.Row
	for p,i in m.people {
		r := &rows[i]
		r.id,r.label = p.id,fmt.aprintf("%s · Unassigned",p.name)
		number := m.assigned[p.id]
		if number!=0 { r.label = fmt.aprintf("%s · Group %d",p.name,number) }
		r.selected = number==g.number
		r.disabled = !r.selected && (number!=0 || g.count>=g.capacity)
		if r.selected {
			r.fill = theme.Green
			append(&members,nav.Row{id=p.id,label=p.name,selected=true,fill=theme.Green})
		}
	}
	all_rows(s,rows)
	groups := make([]nav.Row,len(m.groups))
	for other,i in m.groups {
		groups[i] = {label=fmt.aprintf("Group %d · %d/%d",other.number,other.count,other.capacity),selected=i==m.active}
		if i==m.active { groups[i].fill = theme.Green }
	}
	left,right := split(contracts.body_rect(s),0.45)
	h := (left.h-layout.Gap)*0.47
	grid(v,{left.x,left.y,left.w,h},groups,1,2,&m.group_page,.Group)
	grid(v,{left.x,left.y+h+4,left.w,left.h-h-4},members[:],1,3,&m.member_page,.Select)
	grid(v,right,rows,2,5,&v.c.roster_page,.Select)
}

group_screen :: proc(v: ^View,s: ^nav.State) -> string {
	c := v.c
	m,f := &c.multi,nav.frame(c.n)
	if len(m.groups)==0 { return "No pending groups" }
	s.page,s.page_count = clamp(f.page,0,len(m.groups)-1),len(m.groups)
	g := m.groups[s.page]
	s.title = fmt.aprintf("Group %d of %d",g.number,m.total)
	split_title(s,fmt.aprintf("%s. %s",m.k.number,curriculum.compact_title(c.db.bundle,m.k)),s.title)
	s.primary_info,s.hide_footer = fmt.aprintf("%s · %d students",m.info,len(g.attempts)),true
	rails := make([]contracts.Rail_Action,4)
	rails[0],rails[1] = save_action("save-group","Save group",save_group),discard_action("discard-group","Discard group",discard_group)
	rails[2],rails[3] = discard_action("discard-all","Discard all"),save_action("save-all","Save all")
	rails[2].icon,rails[3].icon,rails[2].font_size,rails[3].font_size = .None,.None,14,14
	s.left_rail_actions = rails
	rows := make([]nav.Row,len(g.attempts))
	for a,i in g.attempts {
		answers,e := repo.draft(c.db,a.attempt_id)
		if e != "" { return e }
		r := &rows[i]
		r.id,r.label,r.status = a.person_id,a.name,"unmarked"
		for sub in m.k.subskills { if answers[sub.id]=="successful" { r.progress_value += 1 } }
		if len(answers)>0 { r.status = "not_yet" }
		if r.progress_value>0 && r.progress_value==len(m.k.subskills) { r.status = "successful" }
	}
	all_rows(s,rows)
	b := contracts.body_rect(s)
	visible := page_slice(v,&b,rows,6,&m.table_page)
	b.h = min(b.h,84*f32(len(visible))-4)
	for &r,i in visible {
		box := layout.cell(b,i,1,len(visible))
		w := min(64,box.h)
		box.w -= 2*(w+4)
		status := "Unmarked"
		if r.status=="successful" { status = "Passed" }
		if r.status=="not_yet" { status = fmt.aprintf("Incomplete · %d/%d passed",r.progress_value,len(m.k.subskills)) }
		add(v,box,fmt.aprintf("%s · %s",r.label,status),.None,{fill=theme.alpha(theme.Navy,25),ink=theme.Navy,size=20})
		for j in 0..<2 {
			color: u32 = j==0 ? theme.Green : theme.Red
			selected := r.status==(j==0 ? "successful" : "not_yet")
			action := add(v,{box.x+box.w+4+f32(j)*(w+4),box.y,w,box.h},"",j==0 ? .Pass : .Edit,
				{icon=j==0 ? .Check : .Close,outlined=true,fill=selected ? color : theme.White,ink=selected ? theme.White : color})
			action.row = &r
		}
	}
	return ""
}
