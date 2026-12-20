package feature_assessment

import "core:testing"
import nav "../../navigation"
import "../../repository/store"

@(test)
empty_timed_roster :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) {
		n := c.n
		ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
		ok(t,nav.refresh(n))
		ok(t,nav.select_row(n,"Splash7:10"))
		ok(t,store.exec(c.db,"DELETE FROM attendance"))
		ok(t,nav.refresh(n))
		v := (^View)(n.state.owner)
		testing.expect(t,v.timed && !v.live && v.heat_summary!=nil)
		empty,disabled := false,false
		for item in v.items {
			if item.action==.Start { disabled = item.style.disabled }
			if item.action==.None && item!=v.heat_summary {
				empty = item.label=="No swimmers available."
				testing.expect(t,!draw_timed(v,{},item))
			}
		}
		testing.expect(t,empty && disabled && len(n.state.rows)==0)
	})
}

@(test)
failed_discard_destination :: proc(t: ^testing.T) {
	fixture(t,proc(t: ^testing.T,c: ^Component) { retained_heat(t,c,.Running,"Pause") })
	fixture(t,proc(t: ^testing.T,c: ^Component) { retained_heat(t,c,.Paused,"Start") })
}

retained_heat :: proc(t: ^testing.T,c: ^Component,phase: Heat_Phase,label: string) {
	n := c.n
	c.now = proc()->u64 { return 900000 }
	ok(t,store.exec(c.db,"UPDATE enrollments SET level='Splash7'"))
	ok(t,nav.refresh(n))
	ok(t,nav.select_row(n,"Splash7:10"))
	ok(t,nav.select_row(n,"p"))
	enter_digit(c,1)
	ok(t,press(n,.Start))
	testing.expect(t,(^View)(n.state.owner).heat_phase==.Ready)
	ok(t,press(n,.Toggle))
	c.heat.started -= 1500
	if phase==.Paused { ok(t,press(n,.Toggle)) }
	else { ok(t,nav.refresh(n)) }
	v := (^View)(n.state.owner)
	advanced := new(bool)
	bind_title(v,proc(data: rawptr,title: string) { (^bool)(data)^ = true },advanced)
	n.features[.Skill_Swimmers].build = proc(owner: rawptr)->(nav.State,string) {
		return {},"Injected setup failure"
	}
	problem := n.state.back_rail_action.run(v)
	testing.expect(t,problem=="Injected setup failure" && n.state.error)
	if !testing.expect(t,n.state.owner==v && nav.frame(n).screen==.Timed_Heat) { return }
	testing.expect(t,len(c.heat.people)==0 && !c.heat.running)
	testing.expect(t,v.heat_phase==phase)
	found := false
	for item in v.items {
		if item.action==.Toggle { found = item.label==label }
	}
	testing.expect(t,found)
	c.now = proc()->u64 { return 910000 }
	testing.expect(t,!tick_heat(v,910000) && !advanced^ && n.state.title=="00:01.5")
}
