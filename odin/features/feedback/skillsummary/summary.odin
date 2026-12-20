package skillsummary

import "core:fmt"
import "../../../domain"
import "../../../contracts"
import nav "../../../navigation"
import "../../../shared/ui/layout"
import "../../../shared/components/actionbutton"
import "../../../shared/ui/theme"
import "../../../shared/ui/text"
import "../../../shared/components/card"
import "../skilldetail"

Snapshot :: struct {
	complete: bool,
	person: domain.Enrollment,
	right: layout.Rect,
	entries: []domain.Feedback,
	progress,details: [2]string,
}

configure :: proc(s: ^contracts.State,person: domain.Enrollment,entries: []domain.Feedback) -> []contracts.Row {
	s.title,s.empty=person.name,"No assessed skills remain incomplete. Unassessed skills are not included here."
	rows:=make([]contracts.Row,len(entries))
	for &entry,i in entries {
		label:=fmt.aprintf("%s · %s",entry.skill.name,nav.progress_text(entry.progress))
		if entry.timed { label=fmt.aprintf("%s · Last heat %s",label,skilldetail.elapsed(entry.timed_elapsed_ms)) }
		rows[i]={id=entry.skill.id,label=label,data=&entry}
	}
	return rows
}

prepare :: proc(s: ^contracts.State,person: domain.Enrollment,entries: []domain.Feedback,complete: bool) -> Snapshot {
	b := contracts.body_rect(s)
	left := b.w*s.header_start_fraction+8
	start := s.page*2
	snap := Snapshot{person=person,complete=complete,right={b.x+left,b.y,b.w-left,b.h},entries=entries[start:min(start+2,len(entries))]}
	for entry,i in snap.entries {
		snap.progress[i],snap.details[i] = nav.progress_text(entry.progress),skilldetail.describe(entry)
	}
	return snap
}

slot :: proc(b: layout.Rect,i: int) -> layout.Rect {
	return layout.cell({b.x,b.y+theme.Target+layout.Gap,b.w,b.h-theme.Target-layout.Gap},i,1,2,8)
}

// First pair selects the filter. Subsequent pairs belong to the two cards.
bounds :: proc(b: layout.Rect,index: int) -> layout.Rect {
	if index<2 { return layout.cell({b.x,b.y,b.w,theme.Target},index,2,1) }
	r := slot(b,index/2-1)
	return layout.cell({r.x+12,r.y+r.h-60,r.w-24,48},index%2,2,1,8)
}

draw :: proc(s: layout.Surface,snap: ^Snapshot,pressed: int) {
	b := snap.right
	for label,i in ([2]string{"In progress","Complete"}) {
		actionbutton.draw(s,bounds(b,i),label,{size=.Large,variant=.Selectable,selected=(i==1)==snap.complete,pressed=pressed == -1-i})
	}
	if len(snap.entries)==0 {
		message := snap.complete ? "No completed skills yet." : "No assessed skills in progress. Unassessed skills are not included here."
		area := card.draw(s,slot(b,0))
		text.draw(s,area,message,{size=18,ink=theme.Muted,center=true})
		return
	}
	for entry,i in snap.entries {
		r := slot(b,i)
		card.draw(s,r)
		text.draw(s,{r.x+16,r.y+8,r.w-32,48},entry.skill.name,{size=20,bold=true,max_lines=2,minimum=16})
		status: u32 = entry.complete ? theme.Success : theme.Accent
		text.draw(s,{r.x+16,r.y+56,r.w-32,24},snap.progress[i],{size=16,ink=status,bold=true})
		text.draw(s,{r.x+16,r.y+84,r.w-32,r.h-148},snap.details[i],{size=16,ink=theme.Muted})
		for label,j in ([2]string{"Attempts","Subskills"}) {
			k:=2+i*2+j
			actionbutton.draw(s,bounds(b,k),label,{size=.Large,variant=.Outline,pressed=pressed == -1-k})
		}
	}
}
