package skilldetail

import "core:fmt"
import "core:strings"
import "../../../domain"
import "../../../contracts"
import nav "../../../navigation"
import "../../../shared/ui/text"
import "../../../shared/ui/layout"
import "../../../shared/components/card"

elapsed :: proc(ms: i64) -> string {
	n := max(0,ms)
	return fmt.aprintf("%02d:%02d.%d",n/60000,n/1000%60,n/100%10)
}

describe :: proc(entry: domain.Feedback) -> string {
	if entry.complete { return "Complete · Three successful observations recorded." }
	parts: [dynamic]string
	if entry.timed {
		append(&parts,fmt.aprintf("Latest timed heat · %d/%d laps · %s",entry.timed_laps,entry.timed_required,elapsed(entry.timed_elapsed_ms)))
	}
	if len(entry.remaining)>0 {
		append(&parts,"Needs practice:")
		for criterion in entry.remaining { append(&parts,fmt.aprintf("• %s",criterion.text)) }
	} else if !entry.timed {
		append(&parts,fmt.aprintf("Latest attempt successful. Needs %d more successful observation(s).",max(0,3-entry.successes)))
	}
	return strings.join(parts[:],"\n")
}

configure :: proc(s: ^contracts.State,person: domain.Enrollment,entries: []domain.Feedback,f: ^nav.Frame) -> []contracts.Row {
	s.title,s.header_action,s.header_width = person.name,"Attempts",120
	s.page_size,s.empty = 1,"This skill is now complete."
	rows: [dynamic]contracts.Row
	for entry in entries {
		if entry.skill.id!=f.skill || entry.version!=f.version { continue }
		s.progress=nav.progress_text(entry.progress)
		nav.append_primary_info(s,entry.skill.name)
		s.empty=fmt.aprintf("Latest attempt successful. Needs %d more successful observation(s).",3-entry.successes)
		if entry.timed {
			append(&rows,contracts.Row{disabled=true,label=fmt.aprintf("Timed heat · %d/%d laps · %s",entry.timed_laps,entry.timed_required,elapsed(entry.timed_elapsed_ms))})
		}
		for criterion in entry.remaining { append(&rows,contracts.Row{disabled=true,label=criterion.text}) }
	}
	return rows[:]
}

compose :: proc(owner: rawptr,surface: layout.Surface) {
	s := &(^nav.Controller)(owner).state
	b := contracts.body_rect(s)
	content := card.draw(surface,b)
	text.draw(surface,content,s.rows[0].label,{size=22,bold=true,minimum=18})
}
