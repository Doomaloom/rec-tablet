package feature_attendance

import "core:fmt"
import nav "../../navigation"
import "../../repository/store"
import "../../repository/classes"
import repo "../../repository/attendance"
import "../../shared/ui/theme"
import "roster"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	finalized: [1024]byte,
	lesson, day: string,
}

init :: proc(c: ^Component, n: ^nav.Controller, db: ^store.Store) {
	c^ = {n=n,db=db}
	n.store = db
	nav.register(n,{owner=c,build=build,prepare=prepare,select_row=select_row},.Attendance)
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	f := nav.frame(c.n)
	state := nav.initial_state(c.n)
	course,err := classes.get_course(c.db,f.course)
	if err != "" { return {},err }
	people,e := classes.list_roster(c.db,f.course)
	if e != "" { return {},e }
	state.primary_info = fmt.aprintf("%s · %s",course.name,course.time)
	date,_ := store.one(c.db,"SELECT date('now','localtime') AS today")
	today := store.str(date,"today")
	if today != "" && (f.lesson != c.lesson || today != c.day) {
		if repo.mark_past_attendance_absent(c.db,f.lesson,today) == "" && len(f.lesson)+len(today) <= len(c.finalized) {
			n := copy(c.finalized[:],transmute([]byte)f.lesson)
			copy(c.finalized[n:],transmute([]byte)today)
			c.lesson,c.day = string(c.finalized[:n]),string(c.finalized[n:n+len(today)])
		}
	}
	marks,problem := repo.attendance_for(c.db,f.lesson)
	if problem != "" { return {},problem }
	nav.paginate(c.n,&state,roster.configure(&state,people,marks))
	return state,""
}

toggle :: proc(c: ^Component,id: string) -> (nav.Row,bool) {
	for row in c.n.state.rows {
		if row.id == id && !row.disabled {
			return roster.mark(row.id,(^roster.Labels)(row.data),row.status=="present" ? "absent" : "present"),true
		}
	}
	return {},false
}

select_row :: proc(owner: rawptr,id: string) -> string {
	c := (^Component)(owner)
	context.allocator = context.temp_allocator
	if row,ok := toggle(c,id); ok {
		if err := repo.set_attendance(c.db,id,nav.frame(c.n).lesson,row.status); err!="" { return err }
		nav.saved(c.n)
	}
	return ""
}

// Queue slots own a copy of both keys. No screen-arena pointers cross threads.
prepare :: proc(owner: rawptr,id: string) -> (nav.Edit,bool) {
	c := (^Component)(owner)
	row,ok := toggle(c,id)
	if !ok { return {},false }
	edit := nav.Edit{row=row,save=save,button={id=row.id,text=row.label,fill=row.fill,ink=theme.White}}
	lesson := nav.frame(c.n).lesson
	edit.size = len(id)+len(lesson)+3
	if edit.size > len(edit.payload) { return {},false }
	edit.payload[0] = row.status=="present" ? 1 : 0
	edit.payload[1],edit.payload[2] = u8(len(id)),u8(len(id)>>8)
	copy(edit.payload[3:],transmute([]byte)id)
	copy(edit.payload[3+len(id):],transmute([]byte)lesson)
	return edit,true
}

save :: proc(payload: []byte) -> string {
	end := 3+int(payload[1])+256*int(payload[2])
	id,lesson := string(payload[3:end]),string(payload[end:])
	return repo.set_attendance((^store.Store)(context.user_ptr),id,lesson,payload[0]==1 ? "present" : "absent")
}
