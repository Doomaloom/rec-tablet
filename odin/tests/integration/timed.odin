package main

import "core:fmt"
import "core:os"
import nav "../../navigation"
import heat "../../features/assessment"
import repo "../../repository/assessment"
import "../../domain"
import wire "../../transfer"

timed_roster :: proc(course: ^wire.ClassInput) {
	names := [?]string{"Alexandria Montgomery-Sutherland","Ben","Chloe","Devon","Emilia","Freya","Gabe","Hana","Isla","Jonah","Kai","Liam","Maya","Nico","Penelope Wellington-MacDonald"}
	course.name,course.level = "Splash 7","Splash7"
	course.swimmers = make([]wire.SwimmerInput,len(names))
	for &p,i in course.swimmers {
		p.source_id,p.name = fmt.aprintf("heat-%02d",i),names[i]
	}
}

// Milliseconds on the injected assessment clock, independent of SDL frame timing.
heat_time: u64

timed_capture :: proc(h: ^Harness, images := true) {
	if images {
		if err := os.make_directory_all("dist/replay/timed"); err!=nil && err!=.Exist { check("Cannot create timed replay directory") }
	}
	n,c := &h.w.n,&h.w.assessment
	heat_time = 1000
	c.now = proc()->u64 { return heat_time }
	check(nav.select_row(n,n.state.rows[0].id))
	check(nav.select_row(n,nav.routes[.Skills]))
	check(nav.select_row(n,"Splash7:10"))
	require(n.state.row_count==15,"Expected timed setup roster")
	f := nav.frame(n)
	prior,err := repo.new_timed_heat(c.db,[]string{n.state.rows[0].id},f.lesson,f.skill,4)
	check(err)
	check(repo.save_timed_heat(c.db,[]domain.Timed_Result{{prior[0].attempt_id,4,4,165000,true}}))

	shot :: proc(h:^Harness,write:bool,name:string) {
		check(nav.refresh(&h.w.n))
		draw(h)
		if write { capture({PNG=name},"dist/replay/timed") }
	}
	shot(h,images,"00-setup")
	require(n.state.rows[0].progress_segments==1 && !n.state.rows[0].selected,"Missing prior success on unselected swimmer")
	for i in 0..<6 { check(nav.select_row(n,n.state.rows[i].id)) }
	heat.enter_digit(c,4)
	shot(h,images,"01-selected")
	require(n.state.rows[0].progress_segments==1 && n.state.rows[0].selected,"Missing prior success on selected swimmer")
	check(heat.start_heat(c))
	shot(h,images,"02-ready")
	heat.toggle_clock(c)
	for lap in 0..<3 {
		heat_time += 38400
		for i in 0..<5-lap { check(heat.record_lap(c,n.state.rows[i].id)) }
	}
	shot(h,images,"03-running")
	heat.toggle_clock(c)
	shot(h,images,"04-paused")
	heat_time += 5000
	heat.toggle_clock(c)
	heat_time += 54300
	check(heat.record_lap(c,n.state.rows[0].id))
	heat_time += 14300
	check(heat.record_lap(c,n.state.rows[1].id))
	require(c.heat.people[0].elapsed_ms==169500 && c.heat.people[1].elapsed_ms==183800,"Unexpected finish times")
	shot(h,images,"05-mixed")
	check(heat.finish_heat(c,false))
	check(nav.refresh(n))
	for i in 0..<n.state.row_count { check(nav.select_row(n,n.state.rows[i].id)) }
	c.roster_page = 1
	heat.enter_digit(c,2)
	shot(h,images,"06-setup-page")
	check(heat.start_heat(c))
	c.heat.page = 1
	shot(h,images,"07-heat-page")

	// The discard commits before navigation builds its destination. A failed
	// build must leave the old view drawable without the cleared heat model.
	n.features[.Skill_Swimmers].build = proc(owner:rawptr)->(nav.State,string) {
		return {},"Injected setup failure"
	}
	problem := n.state.back_rail_action.run(n.state.owner)
	require(problem=="Injected setup failure" && len(c.heat.people)==0,"Expected discard followed by failed setup")
	require(nav.frame(n).screen==.Timed_Heat && h.v.state.screen=="timed_heat" && h.v.state.error,"Expected retained heat with error")
	draw(h)
}
