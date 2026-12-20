package swimmerpicker

import "core:fmt"
import "../../../contracts"
import "../../../domain"
import "../../../shared/ui/layout"
import "../../../shared/ui/button"
import "../../../shared/ui/text"

configure :: proc(s: ^contracts.State,people: []domain.Enrollment,selected: string) {
	s.title,s.empty = "Feedback","No swimmers loaded."
	s.rows = make([]contracts.Row,len(people))
	s.row_count = len(people)
	s.header_start_fraction = 0.28
	s.always_show_page_position = true
	for person,i in people {
		label := person.name
		if !person.active { label=fmt.aprintf("%s · Former enrollment",label) }
		s.rows[i] = {id=person.id,label=label,selected=person.id==selected}
	}
}

// Large rosters use the last grid slot for independent roster controls.
Slots :: 12
Previous :: -7
Next :: -8

page_count :: proc(s: ^contracts.State) -> int {
	if len(s.rows)<=Slots { return 1 }
	return (len(s.rows)+Slots-2)/(Slots-1)
}

visible :: proc(s: ^contracts.State,page: int) -> (int,int) {
	if len(s.rows)<=Slots { return 0,len(s.rows) }
	first:=page*(Slots-1)
	return first,min(first+Slots-1,len(s.rows))
}

bounds :: proc(s: ^contracts.State,i: int) -> layout.Rect {
	b := contracts.body_rect(s)
	return layout.cell({b.x,4,b.w*s.header_start_fraction,b.h+b.y-4},i,1,Slots)
}

hit :: proc(s: ^contracts.State,page: int,x,y: f32) -> int {
	first,end:=visible(s,page)
	for i in first..<end {
		if layout.contains(bounds(s,i-first),x,y) { return i+1 }
	}
	if count:=page_count(s); count>1 {
		b:=bounds(s,Slots-1)
		if page>0 && layout.contains(layout.cell(b,0,3,1),x,y) { return Previous }
		if page+1<count && layout.contains(layout.cell(b,2,3,1),x,y) { return Next }
	}
	return 0
}

draw :: proc(s: ^contracts.State,surface: layout.Surface,page,pressed: int) {
	first,end:=visible(s,page)
	for i in first..<end {
		row:=s.rows[i]
		button.draw(surface,bounds(s,i-first),row.label,{size=18,minimum=16,max_lines=1,selectable=true,selected=row.selected,pressed=pressed==i+1})
	}
	if count:=page_count(s); count>1 {
		b:=bounds(s,Slots-1)
		buf: [32]byte
		button.draw(surface,layout.cell(b,0,3,1),"",{icon=.Back,pressed=pressed==Previous,disabled=page==0})
		text.draw(surface,layout.cell(b,1,3,1),fmt.bprintf(buf[:],"%d/%d",page+1,count),{center=true,size=18,bold=true})
		button.draw(surface,layout.cell(b,2,3,1),"",{icon=.Next,pressed=pressed==Next,disabled=page+1==count})
	}
}
