package feature_assessment

import nav "../../navigation"
import "../../contracts"
import "../../domain"
import "../../repository/classes"
import "../../repository/attendance"
import repo "../../repository/assessment"
import "../../shared/ui/theme"

eligible :: proc(c: ^Component,level: string) -> ([]domain.Enrollment,string) {
	f := nav.frame(c.n)
	people,e := classes.list_roster(c.db,f.course)
	if e != "" { return nil,e }
	a,err := attendance.attendance_for(c.db,f.lesson)
	if err != "" { return nil,err }
	n := 0
	for person in people {
		if person.active && person.level == level && a[person.id] == "present" {
			people[n] = person
			n += 1
		}
	}
	return people[:n],""
}

all_rows :: proc(s: ^nav.State,rows: []nav.Row) {
	s.rows,s.row_count,s.page_size = rows,len(rows),max(1,len(rows))
}

split_title :: proc(s: ^nav.State,left,right: string) {
	s.split_header = new(contracts.Split_Header)
	s.split_header^ = {left,right}
}

save_action :: proc(id,label: string,run: contracts.Action = save_all) -> contracts.Rail_Action {
	return {id=id,label=label,run=run,icon=.Check,fill=theme.Success,ink=theme.On_Action}
}
discard_action :: proc(id,label: string,run: contracts.Action = discard_all) -> contracts.Rail_Action {
	return {id=id,label=label,run=run,icon=.Close,fill=theme.Danger,ink=theme.On_Action}
}

save_rails :: proc(s: ^nav.State) {
	s.home_rail_action = new(contracts.Rail_Action)
	s.home_rail_action^ = save_action("save","Save")
	s.back_rail_action = new(contracts.Rail_Action)
	s.back_rail_action^ = discard_action("discard","Discard")
}

save_all :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string { return finish((^Component)(p),true,true) },c)
}
discard_all :: proc(o: rawptr) -> string {
	c := (^View)(o).c
	return nav.run(c.n,proc(p: rawptr)->string { return finish((^Component)(p),false,true) },c)
}

Undo :: struct { c: ^Component,person,skill,version: string }
undo :: proc(owner: rawptr) {
	u := (^Undo)(owner)
	nav.run(u.c.n,proc(o: rawptr)->string {
		context.allocator = context.temp_allocator
		a := (^Undo)(o)
		return repo.remove_latest_success(a.c.db,a.person,a.skill,a.version)
	},u)
}
progress_row :: proc(c: ^Component,p: domain.Enrollment,key,version: string) -> (nav.Row,string) {
	progress,e := repo.progress(c.db,p.id,key,version)
	if e != "" { return {},e }
	row := nav.Row{id=p.id,label=p.name,progress_segments=clamp(progress.successes,0,3)}
	if progress.successes > 0 {
		a := new(Undo)
		a^ = {c,p.id,key,version}
		row.hold_owner,row.on_hold,row.hold_ms = a,undo,2000
	}
	return row,""
}
