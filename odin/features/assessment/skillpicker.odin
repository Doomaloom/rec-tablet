package feature_assessment

import "core:fmt"
import nav "../../navigation"
import "../../contracts"
import "../../curriculum"
import "../../repository/store"
import "../../repository/classes"
import "../../shared/ui/layout"

choose_mode :: proc(owner: rawptr) {
	item := (^Control)(owner)
	nav.select_row(item.c.n,item.row.id)
}

skills :: proc(v: ^View,s: ^nav.State,version: string) -> string {
	c := v.c
	s.title = "Choose a Skill"
	s.tick_body,s.body_deadline_ms = tick_hold,&v.hold_until
	s.empty = "No enrolled swimmers with an assigned level."
	cat,e := store.catalog_for(c.db,version)
	if e != "" { return e }
	people,err := classes.list_roster(c.db,nav.frame(c.n).course)
	if err != "" { return err }
	rows: [dynamic]nav.Row
	seen: map[string]bool
	chosen := -1
	for p in people {
		if !p.active || p.level == "" || seen[p.level] { continue }
		seen[p.level] = true
		level := curriculum.level(cat,p.level)
		if level == nil || len(level.skills) == 0 {
			append(&rows,nav.Row{id=p.level,label=fmt.aprintf("%s · Missing curriculum · update swimmer level",p.level),disabled=true})
			continue
		}
		for &skill in level.skills {
			label := fmt.aprintf("%s. %s",skill.number,curriculum.compact_title(c.db.bundle,&skill))
			if limit,description := benchmark(skill.id); limit > 0 {
				label = fmt.aprintf("%s · Timed heat · %s",label,description)
			}
			params := new(nav.Parameters)
			params.level,params.version = p.level,version
			if chosen == -1 || skill.id == c.selected { chosen = len(rows) }
			append(&rows,nav.Row{id=skill.id,label=label,data=params})
		}
	}
	if chosen >= 0 { rows[chosen].selected = true; c.selected = nav.frame_store(c.n,rows[chosen].id) }
	s.page_size = min(20,max(1,len(rows)))
	nav.paginate(c.n,s,rows[:])
	b := contracts.body_rect(s)
	if len(rows) == 0 { add(v,b,"No skills available.",.None); return "" }
	columns := len(rows) > 6 ? 2 : 1
	s.columns = columns
	count := (s.page_size+columns-1)/columns
	for &row,i in s.rows {
		box := layout.cell(b,i/count,columns,1)
		box.y += layout.Gap
		box.h -= layout.Gap
		item := add(v,layout.cell(box,i%count,1,count),row.label,.Skill,{size=18,minimum=16,selectable=true})
		item.row = &row
		if !row.disabled && !curriculum.is_timed_skill(row.id) {
			row.on_hold,row.hold_owner,row.hold_ms = choose_mode,item,2000
		}
	}
	return ""
}

swimmers :: proc(v: ^View,s: ^nav.State,version: string) -> string {
	c := v.c
	f := nav.frame(c.n)
	skill,e := store.skill(c.db,version,f.skill)
	if e != "" { return e }
	people,err := eligible(c,f.level)
	if err != "" { return err }
	rows := make([]nav.Row,len(people))
	for p,i in people {
		rows[i],err = progress_row(c,p,f.skill,version)
		if err != "" { return err }
	}
	s.title = "Choose a Swimmer"
	mode_switch(s,skill,false)
	all_rows(s,rows)
	s.tick_body,s.body_deadline_ms = tick_hold,&v.hold_until
	grid(v,contracts.body_rect(s),rows,2,6,&c.roster_page,.Select)
	return ""
}
