package datepicker

import "core:fmt"
import "core:strconv"
import dt "core:time/datetime"
import "../../../contracts"
import "../../../platform/sdl"
import "../../../shared/ui/button"
import "../../../shared/components/card"
import "../../../shared/ui/layout"
import "../../../shared/ui/text"
import "../../../shared/ui/theme"

Component :: struct {
	owner: rawptr,
	select_date: proc(rawptr,string) -> string,
	month: int,
	title: string,
	items: [49]contracts.Row,
	body: layout.Rect,
	pressed: int,
}

parse :: proc(value: string) -> (dt.Date,bool) {
	if len(value)!=10 || value[4]!='-' || value[7]!='-' { return {},false }
	y,_ := strconv.parse_int(value[:4],10)
	m,_ := strconv.parse_int(value[5:7],10)
	d,_ := strconv.parse_int(value[8:],10)
	date := dt.Date{i64(y),i8(m),i8(d)}
	_,err := dt.date_to_ordinal(date)
	return date,err==nil
}

configure :: proc(c: ^Component,state: ^contracts.State,dates: []string,selected,today: string) -> []contracts.Row {
	state.title,state.empty = "Lesson Date","Import a class package to add lesson dates."
	state.page_size = max(1,len(dates))
	if len(dates)==0 { return nil }
	date,ok := parse(selected)
	if !ok { date,_ = parse(today) }
	if c.month==0 { c.month = max(12,int(date.year)*12+int(date.month)-1) }
	first := dt.Date{i64(c.month/12),i8(c.month%12+1),1}
	ordinal,_ := dt.date_to_ordinal(first)
	start := 7+int(dt.day_of_week(ordinal))
	count,_ := dt.last_day_of_month(first.year,first.month)
	c.title = fmt.aprintf("%v %d",dt.Month(first.month),first.year)
	c.body = contracts.body_rect(state)
	c.pressed = 0
	for &item,i in c.items {
		item = {disabled=true}
		if i<7 { item.label,item.selected = fmt.aprintf("%v",dt.Weekday(i))[:3],true }
		if i>=start && i<start+int(count) { item.label = fmt.aprintf("%d",i-start+1) }
	}
	rows := make([]contracts.Row,len(dates))
	for id,i in dates {
		d,valid := parse(id)
		if !valid { continue }
		o,_ := dt.date_to_ordinal(d)
		rows[i] = {id=id,label=fmt.aprintf("%v, %s %02d, %d",dt.day_of_week(o),fmt.aprintf("%v",dt.Month(d.month))[:3],d.day,d.year),selected=id==selected}
		if d.year==first.year && d.month==first.month {
			item := &c.items[start+int(d.day)-1]
			item.id,item.disabled,item.selected = id,false,rows[i].selected
		}
	}
	return rows
}

bounds :: proc(c: ^Component,index: int) -> layout.Rect {
	b := c.body
	if index == -1 { return {b.x,b.y,88,48} }
	if index == -2 { return {b.x+b.w-88,b.y,88,48} }
	return layout.cell({b.x,b.y+52,b.w,b.h-52},index,7,7)
}

compose :: proc(owner: rawptr,s: layout.Surface) {
	c := (^Component)(owner)
	b := c.body
	card.draw(s,b)
	button.draw(s,bounds(c,-1),"",{icon=.Back,pressed=c.pressed == -1})
	button.draw(s,bounds(c,-2),"",{icon=.Next,pressed=c.pressed == -2})
	text.draw(s,{b.x+92,b.y,b.w-184,48},c.title,{bold=true,center=true,size=24})
	layout.panel(s,{b.x+2,b.y+52,b.w-4,bounds(c,0).h},theme.Wash,0,0,0)
	for item,i in c.items {
		if item.label=="" { continue }
		r := bounds(c,i)
		if i<7 {
			text.draw(s,r,item.label,{size=19,center=true,bold=true,ink=theme.Selected_Text})
		} else if item.disabled {
			text.draw(s,r,item.label,{size=20,center=true,ink=theme.Muted})
		} else {
			fill,ink := u32(theme.Background),u32(theme.Accent)
			if item.selected { fill,ink = theme.Accent,theme.On_Action }
			button.draw(s,layout.inset(r,4),item.label,{fill=fill,ink=ink,outlined=true,
				outline_ink=theme.Accent,pressed=c.pressed==i,size=22})
		}
	}
}

// Month arrows return a delta. Scheduled dates dispatch through the owner.
handle :: proc(c: ^Component,e: sdl.Event) -> (bool,int) {
	hit := 0
	for i in -2..<len(c.items) {
		if i>=0 && c.items[i].disabled { continue }
		if layout.contains(bounds(c,i),e.x,e.y) { hit=i; break }
	}
	#partial switch e.kind {
	case .Down: c.pressed=hit; return hit!=0,0
	case .Move,.Up:
		if c.pressed==0 { return false,0 }
		if c.pressed!=hit { c.pressed=0; return true,0 }
		if e.kind==.Up {
			c.pressed=0
			if hit<0 { return true,hit == -1 ? -1 : 1 }
			c.select_date(c.owner,c.items[hit].id)
		}
		return true,0
	}
	return false,0
}
