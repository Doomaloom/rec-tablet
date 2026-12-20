package feature_assessment

import nav "../../navigation"
import "../../curriculum"
import "../../repository/store"
import repo "../../repository/assessment"
import "../../shared/ui/theme"
import "../../shared/ui/layout"

checklist :: proc(v: ^View,s: ^nav.State,b: layout.Rect,k: ^curriculum.Skill,answers: map[string]string,class := false) {
	rows := make([]nav.Row,len(k.subskills))
	all_rows(s,rows)
	if len(rows) == 0 { add(v,b,"No criteria available.",.None); return }
	cols := !class && len(rows)>6 ? 2 : 1
	count := (len(rows)+cols-1)/cols
	for sub,i in k.subskills {
		row := &rows[i]
		row^ = {id=sub.id,label=sub.text,status=answers[sub.id]}
		style_mark(row)
		item := add(v,layout.cell(b,i,cols,count),row.label,.Select,{size=20,minimum=14,max_lines=-1})
		if !class { item.style.fill,item.style.ink = theme.alpha(theme.Navy,25),theme.Navy }
		item.row = row
	}
}

style_mark :: proc(r: ^nav.Row) {
	r.selected = r.status == "successful"
	r.fill = 0
	if r.selected { r.fill = theme.Green }
	else if r.status == "not_yet" { r.fill = theme.Amber }
}

current_attempt :: proc(c: ^Component) -> string {
	f := nav.frame(c.n)
	if f.screen == .Class_Assessment && f.page < len(c.class) { return c.class[f.page].attempt_id }
	return f.attempt
}

toggle :: proc(c: ^Component,id: string) -> (nav.Row,bool) {
	for r in c.n.state.rows {
		if r.id != id { continue }
		row := r
		row.status = r.status == "successful" ? (nav.frame(c.n).review ? "not_yet" : "unmarked") : "successful"
		style_mark(&row)
		return row,true
	}
	return {},false
}

toggle_mark :: proc(c: ^Component,id: string) -> string {
	if r,ok := toggle(c,id); ok {
		if nav.frame(c.n).screen == .Multi_Student { c.multi.edit[r.id] = r.status; return "" }
		return repo.mark(c.db,current_attempt(c),id,r.status)
	}
	return ""
}

mark :: proc(o: rawptr,status: string) -> string {
	context.allocator = context.temp_allocator
	c := (^Component)(o)
	if nav.frame(c.n).screen == .Assessment && len(c.n.state.rows)>0 {
		return repo.mark(c.db,current_attempt(c),c.n.state.rows[0].id,status)
	}
	return ""
}

// Copy both identifiers and the desired absolute mark into the queue. A
// worker never reads UI memory, even across rapid toggles of the same cell.
prepare :: proc(o: rawptr,id: string) -> (nav.Edit,bool) {
	c := (^Component)(o)
	f := nav.frame(c.n)
	if f.review || (f.screen != .Class_Assessment && f.screen != .Assessment && f.screen != .Multi_Student) { return {},false }
	r,ok := toggle(c,id)
	if !ok { return {},false }
	edit := nav.Edit{row=r,button={id=r.id,text=r.label,fill=r.fill,selected=r.selected}}
	if f.screen == .Multi_Student { c.multi.edit[r.id] = r.status; return edit,true }
	a := current_attempt(c)
	if len(a)>255 || len(a)+len(id)+2>len(edit.payload) { return {},false }
	edit.save,edit.size = save_mark,2+len(a)+len(id)
	edit.payload[0],edit.payload[1] = byte(len(a)),byte(r.selected)
	copy(edit.payload[2:],transmute([]byte)a)
	copy(edit.payload[2+len(a):],transmute([]byte)id)
	return edit,true
}

save_mark :: proc(data: []byte) -> string {
	context.allocator = context.temp_allocator
	n := 2+int(data[0])
	return repo.mark((^store.Store)(context.user_ptr),string(data[2:n]),string(data[n:]),data[1] == 1 ? "successful" : "unmarked")
}
