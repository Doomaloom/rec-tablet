package feature_feedback

import "core:fmt"
import "../../domain"
import nav "../../navigation"
import "../../contracts"
import "../../shared/components/card"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import "../../shared/ui/text"

subskills :: proc(s: ^nav.State,person: domain.Enrollment,entries: []domain.Feedback,f: ^nav.Frame) -> []nav.Row {
	s.title=fmt.aprintf("Subskills · %s",person.name)
	s.empty="No subskills missed across saved attempts."
	s.always_show_page_position=true
	for entry in entries {
		if entry.skill.id!=f.skill || entry.version!=f.version { continue }
		s.primary_info=entry.skill.name
		rows:=make([]nav.Row,len(entry.missed_subskills))
		for miss,i in entry.missed_subskills {
			rows[i]={id=miss.subskill.id,label=miss.subskill.text,status=fmt.aprintf("Missed %d of %d saved attempts",miss.count,entry.assessed)}
		}
		return rows
	}
	return nil
}

compose_subskills :: proc(owner: rawptr,surface: layout.Surface) {
	s := &(^nav.Controller)(owner).state
	for row,i in s.rows {
		b := layout.cell(contracts.body_rect(s),i,1,6)
		card.draw(surface,b)
		text.draw(surface,{b.x+16,b.y+8,b.w*.72-32,b.h-16},row.label,{size=18,bold=true,minimum=16})
		text.draw(surface,{b.x+b.w*.72,b.y+8,b.w*.28-16,b.h-16},row.status,{size=16,ink=theme.Muted,bold=true})
	}
}
