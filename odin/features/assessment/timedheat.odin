package feature_assessment

import "core:fmt"
import "core:strings"
import "core:mem/virtual"
import nav "../../navigation"
import "../../contracts"
import "../../domain"
import "../../platform/sdl"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import repo "../../repository/assessment"

Heat_Phase :: enum { Ready, Running, Paused }

Heat_Row :: struct {
	name: string,
	elapsed_ms: i64,
}

Heat :: struct {
	selection: [dynamic]string,
	people: []domain.Timed_Participant,
	laps,digits,page: int,
	started,elapsed: u64,
	running: bool,
}

benchmark :: proc(key: string) -> (i64,string) {
	switch key {
	case "Splash7:10": return 180000,"100 m · 3:00 limit (100 yd · 2:40)"
	case "Splash8:9": return 360000,"200 m · 6:00 limit (200 yd · 5:20)"
	case "Splash9:11": return 540000,"300 m · 9:00 limit (300 yd · 8:00)"
	}
	return 0,""
}

toggle_heat :: proc(c: ^Component,id: string) -> string {
	if !c.ready { if e := begin_session(c); e != "" { return e } }
	context.allocator = virtual.arena_allocator(&c.session)
	for p,i in c.heat.selection {
		if p == id { ordered_remove(&c.heat.selection,i); return "" }
	}
	append(&c.heat.selection,nav.frame_store(c.n,id))
	return ""
}

enter_digit :: proc(c: ^Component,digit: int) {
	if c.heat.digits < 3 {
		c.heat.laps = 10*c.heat.laps+digit
		c.heat.digits += 1
	}
}

setup_heat :: proc(v: ^View,s: ^nav.State,version: string) -> string {
	v.timed = true
	c := v.c
	f,h := nav.frame(c.n),&c.heat
	people,e := eligible(c,f.level)
	if e != "" { return e }
	rows := make([]nav.Row,len(people))
	for p,i in people {
		rows[i],e = progress_row(c,p,f.skill,version)
		if e != "" { return e }
		rows[i].status = "unselected"
		for id in h.selection {
			if id == p.id { rows[i].status,rows[i].selected,rows[i].fill = "selected",true,theme.Green }
		}
	}
	s.title = "Set Up Timed Heat"
	_,s.primary_info = benchmark(f.skill)
	s.tick_body,s.body_deadline_ms = tick_hold,&v.hold_until
	save_rails(s)
	s.home_rail_action = nil
	all_rows(s,rows)
	left,b := split(contracts.body_rect(s),0.5)
	grid(v,left,rows,2,6,&c.roster_page,.Select)
	value := ""
	if h.digits > 0 { value = fmt.aprintf("%0*d",h.digits,h.laps) }
	v.heat_summary = add(v,{b.x,b.y,b.w,48},fmt.aprintf("Laps needed: %s",value),.None)
	keys := layout.Rect{b.x,b.y+52,b.w,b.h-104}
	for i in 0..<10 {
		digit := (i+1)%10
		item := add(v,layout.cell(keys,i,3,4),fmt.aprintf("%d",digit),.Digit,{size=32,fill=theme.Surface,ink=theme.Accent,outlined=true,outline_ink=theme.Line})
		item.value = digit
	}
	clear_box := layout.cell(keys,10,3,4)
	clear_box.w = 2*clear_box.w+layout.Gap
	add(v,clear_box,"Clear",.Clear,{fill=theme.alpha(theme.Navy,25),ink=theme.Blue})
	add(v,{b.x,b.y+b.h-48,b.w,48},"Continue to heat",.Start,{fill=theme.Accent,disabled=len(h.selection)==0 || h.laps==0})
	return ""
}

start_heat :: proc(c: ^Component) -> string {
	h,f := &c.heat,nav.frame(c.n)
	if len(h.selection)==0 || h.laps<1 || h.laps>999 { return "" }
	current,e := eligible(c,f.level)
	if e != "" { return e }
	valid: map[string]bool
	for p in current { valid[p.id] = true }
	for id in h.selection { if !valid[id] { return "Swimmer attendance changed. Select swimmers again." } }
	context.allocator = virtual.arena_allocator(&c.session)
	list,err := repo.new_timed_heat(c.db,h.selection[:],f.lesson,f.skill,h.laps)
	if err != "" { return err }
	h.people,h.page,h.running,h.elapsed = list,0,false,0
	nav.push(c.n,.Timed_Heat)
	return ""
}

clock :: proc(c: ^Component) -> u64 {
	if c.now != nil { return c.now() }
	return sdl.ticks()
}

// Direct navigation and synthetic events lack a timestamp. Fall back to the
// injected clock for these, keeping playback and real input on the same axis.
release_time :: proc(c: ^Component,stamp: u64) -> u64 {
	now := clock(c)
	return stamp == 0 || stamp > now ? now : stamp
}

elapsed :: proc(c: ^Component,stamp: u64 = 0) -> u64 {
	h := &c.heat
	if !h.running { return h.elapsed }
	at := release_time(c,stamp)
	return h.elapsed+(max(h.started,at)-h.started)
}

toggle_clock :: proc(c: ^Component,stamp: u64 = 0) {
	h := &c.heat
	if h.running { h.elapsed = elapsed(c,stamp) } else { h.started = release_time(c,stamp) }
	h.running = !h.running
}

format_time :: proc(buf: []byte,ms: u64) -> string {
	return fmt.bprintf(buf,"%02d:%02d.%d",ms/60000,ms/1000%60,ms/100%10)
}

bind_title :: proc(o: rawptr,update: proc(rawptr,string),data: rawptr) {
	v := (^View)(o)
	v.update,v.target = update,data
}

tick_heat :: proc(o: rawptr,now: u64) -> bool {
	v := (^View)(o)
	if !v.c.heat.running || v.update == nil { return false }
	v.update(v.target,format_time(v.title[:],elapsed(v.c)))
	return true
}

heat_screen :: proc(v: ^View,s: ^nav.State) -> string {
	v.timed,v.live = true,true
	c := v.c
	h := &c.heat
	limit,description := benchmark(nav.frame(c.n).skill)
	if limit==0 || len(h.people)==0 { return "No active timed heat" }
	s.title,s.primary_info,s.header_title_font_size = format_time(v.title[:],elapsed(c)),description,46
	s.bind_title = bind_title
	v.heat_phase = h.running ? .Running : h.elapsed>0 ? .Paused : .Ready
	if h.running { s.tick_body,s.body_interval_ms = tick_heat,100 }
	save_rails(s)
	b := contracts.body_rect(s)
	bar := layout.Rect{b.x,b.y,b.w,64}
	add(v,layout.cell(bar,0,2,1),v.heat_phase==.Running ? "Pause" : "Start",.Toggle,{size=26,fill=theme.Green,ink=theme.White})
	add(v,layout.cell(bar,1,2,1),"Reset",.Reset,{size=26,fill=theme.alpha(theme.Navy,25),ink=theme.Blue})
	rows := make([]nav.Row,len(h.people))
	// A failed transition can leave this view visible after the heat is cleared.
	v.heat_rows = make([]Heat_Row,len(h.people))
	for p,i in h.people {
		v.heat_rows[i] = {strings.clone(p.name),p.elapsed_ms}
		r := &rows[i]
		r.id,r.status = fmt.aprintf("timed-lap:%s",p.person_id),"in_progress"
		r.progress_value,r.progress_total = p.laps_completed,p.laps_required
		r.label = fmt.aprintf("%s · %d/%d laps",p.name,p.laps_completed,p.laps_required)
		if p.laps_completed >= p.laps_required {
			buf: [32]byte
			r.label = fmt.aprintf("%s · %s",r.label,format_time(buf[:],u64(p.elapsed_ms)))
			r.status = "not_yet"
			if p.elapsed_ms<=limit { r.status,r.fill,r.selected = "successful",theme.Green,true }
		}
	}
	all_rows(s,rows)
	grid(v,{b.x,b.y+68,b.w,b.h-68},rows,2,6,&h.page,.Select)
	return ""
}

record_lap :: proc(c: ^Component,id: string,stamp: u64 = 0) -> string {
	if !c.heat.running || len(id)<=len("timed-lap:") { return "" }
	for &p in c.heat.people {
		if id[len("timed-lap:"):] != p.person_id || p.laps_completed>=p.laps_required { continue }
		at := elapsed(c,stamp)
		count,e := repo.record_timed_lap(c.db,p.attempt_id)
		if e != "" { return e }
		p.laps_completed = count
		if count>=p.laps_required { p.elapsed_ms = i64(at) }
		break
	}
	return ""
}

heat_ids :: proc(c: ^Component) -> []string {
	ids := make([]string,len(c.heat.people))
	for p,i in c.heat.people { ids[i] = p.attempt_id }
	return ids
}

reset_heat :: proc(c: ^Component) -> string {
	if e := repo.reset_timed_heat(c.db,heat_ids(c)); e != "" { return e }
	c.heat.running,c.heat.elapsed = false,0
	for &p in c.heat.people { p.laps_completed,p.elapsed_ms = 0,0 }
	return ""
}

finish_heat :: proc(c: ^Component,save: bool) -> string {
	err: string
	if save {
		at := i64(elapsed(c))
		limit,_ := benchmark(nav.frame(c.n).skill)
		results := make([]domain.Timed_Result,len(c.heat.people))
		for p,i in c.heat.people {
			done := p.laps_completed>=p.laps_required
			results[i] = {p.attempt_id,p.laps_required,p.laps_completed,done ? p.elapsed_ms : at,done && p.elapsed_ms<=limit}
		}
		err = repo.save_timed_heat(c.db,results)
	} else { err = repo.discard_timed_heat(c.db,heat_ids(c)) }
	if err == "" {
		c.heat = {}
		nav.pop(c.n)
		if nav.frame(c.n).screen == .Timed_Laps { nav.pop(c.n) }
	}
	return err
}
