package roster

import "core:fmt"
import "../../../domain"
import "../../../contracts"
import "../../../shared/ui/theme"

Labels :: struct { name, present, absent: string }

mark :: proc(id: string, labels: ^Labels, status: string) -> contracts.Row {
	row := contracts.Row{id=id, data=labels, status=status, fill=theme.Surface}

	switch status {
	case "present": row.label = labels.present
	case "absent": row.label = labels.absent
	case: row.status = "unmarked"
	}
	return row
}

configure :: proc(state: ^contracts.State, swimmers: []domain.Enrollment, marks: map[string]string) -> []contracts.Row {
	state.title, state.empty = "Attendance", "No enrolled swimmers."
	state.draw_row = draw_row
	state.page_size, state.columns = 12, 2
	rows := make([]contracts.Row,len(swimmers))
	count := 0
	for &person in swimmers {
		if !person.active { continue }
		labels := new(Labels)
		labels^ = {person.name,fmt.aprintf("%s · Present",person.name),fmt.aprintf("%s · Absent",person.name)}
		rows[count] = mark(person.id,labels,marks[person.id])
		if rows[count].status=="unmarked" { rows[count].label=fmt.aprintf("%s · Unmarked",person.name) }
		count += 1
	}
	return rows[:count]
}
