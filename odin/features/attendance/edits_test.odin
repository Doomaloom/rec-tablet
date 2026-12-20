package feature_attendance

import "core:fmt"
import "core:testing"
import "core:time"
import "../../domain"
import nav "../../navigation"
import "roster"

@(test)
benchmark_prepare_edit :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	n := new(nav.Controller)
	nav.reset(n)
	f := nav.frame(n)
	f.screen,f.lesson=.Attendance,"lesson"
	people: [12]domain.Enrollment
	for &person,i in people { person={id=fmt.aprintf("person-%d",i),name="Long · Swimmer Name",active=true} }
	n.state.rows=roster.configure(&n.state,people[:],nil)
	c:=Component{n=n}
	iterations :: 20000
	first:=time.tick_now()
	for _ in 0..<iterations {
		edit,ok:=prepare(&c,"person-11")
		if !ok { testing.expect(t,false); return }
		n.state.rows[11]=edit.row
	}
	elapsed:=time.duration_nanoseconds(time.tick_since(first))
	fmt.printf("Attendance prepare, last of 12: %d ns/edit (%d iterations)\n",elapsed/iterations,iterations)
	testing.expect(t,n.state.rows[11].label=="Long · Swimmer Name · Absent")
	_,ok:=prepare(&c,"unknown")
	testing.expect(t,!ok)
}
