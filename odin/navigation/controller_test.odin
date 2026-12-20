package navigation

import "../contracts"
import "core:testing"
import "core:fmt"

Fixture :: struct {
	c: Controller,
	builds, edits, changes: int,
	build_error, action_error, disk_error: bool,
	persisted: byte,
}

test_build :: proc(owner: rawptr) -> (State, string) {
	f := (^Fixture)(owner)
	f.builds += 1
	state := initial_state(&f.c)
	rows := make([]Row, 7)
	for &row, i in rows { row.id = fmt.aprintf("row-%d", i) }
	if f.persisted == 1 { rows[0].status = "done" }
	rows[1].disabled = true
	paginate(&f.c, &state, rows)
	if f.build_error { return {}, fmt.aprintf("failure %d", f.builds) }
	return state, ""
}

test_select :: proc(owner: rawptr, id: string) -> string {
	f := (^Fixture)(owner)
	f.c.date = "2026-09-11"
	push(&f.c, .Dates).lesson = "morning"
	if f.action_error { return "selection failed" }
	return ""
}

test_feature :: proc(f: ^Fixture) -> Feature {
	return {owner = f, build = test_build, select_row = test_select, prepare = test_prepare}
}

@(test)
history_and_paging :: proc(t: ^testing.T) {
	f: Fixture
	c := &f.c
	if !testing.expect(t, init(c, "2026-09-04")) { return }
	defer destroy(c)
	register(c, test_feature(&f), .Classes, .Dates)
	p := presenter(c)
	testing.expect(t, refresh(c) == "")
	s := p.snapshot(p.owner)
	testing.expect(t, s.screen == "classes" && s.page_size == 6 && s.page_count == 2 && len(s.rows) == 6)
	select_row(c, "row-1")
	testing.expect(t, f.builds == 1)
	f.action_error = true
	testing.expect(t, select_row(c, "row-0") == "selection failed")
	f.action_error, f.build_error = false, true
	testing.expect(t, select_row(c, "row-0") == "failure 2")
	testing.expect(t, c.date == "2026-09-04" && c.history.count == 1 && c.state.rows[0].id == "row-0")
	f.build_error = false
	p.dismiss(p.owner)
	p.page(p.owner, 10)
	testing.expect(t, c.state.page == 1 && len(c.state.rows) == 1)
	select_row(c, "row-6")
	testing.expect(t, c.state.screen == "dates" && c.state.page == 0 && frame(c).lesson == "morning")
	p.back(p.owner)
	testing.expect(t, c.state.screen == "classes" && c.state.page == 1)
	p.home(p.owner)
	testing.expect(t, c.state.page == 0 && c.date == "2026-09-11" && !c.state.error)
}

test_write :: proc(payload: []byte) -> string {
	f := (^Fixture)(context.user_ptr)
	if payload[1] == 1 { return fmt.tprintf("disk full") }
	f.persisted = payload[0]
	return ""
}

test_prepare :: proc(owner: rawptr, id: string) -> (Edit, bool) {
	f := (^Fixture)(owner)
	if id != "row-0" { return {}, false }
	e := Edit{save = test_write, row = f.c.state.rows[0], size = 2}
	if e.row.status == "" {
		e.row.status = "done"
		e.payload[0] = 1
	} else {
		e.row.status = ""
	}
	if f.disk_error { e.payload[1] = 1 }
	e.button.id = id
	return e, true
}

@(test)
edits_before_navigation :: proc(t: ^testing.T) {
	f: Fixture
	c := &f.c
	if !testing.expect(t, init(c, "")) { return }
	defer destroy(c)
	register(c, test_feature(&f), .Classes, .Assessment)
	push(c, .Assessment)
	refresh(c)
	if !testing.expect(t, enable_async_saves(c, &f)) { return }
	subscribe_edits(c, proc(o: rawptr, b: contracts.Button_Update) { (^Fixture)(o).edits += 1 }, &f)
	subscribe(c, proc(o: rawptr) { (^Fixture)(o).changes += 1 }, &f)
	f.disk_error = true
	select_row(c, "row-0")
	testing.expect(t, c.state.rows[0].status == "done" && f.edits == 1 && f.changes == 0)
	back(c)
	select_row(c, "row-0")
	testing.expect(t, busy(c) && f.edits == 1 && frame(c).screen == .Assessment)
	drain_saves(c)
	testing.expect(t, c.state.error && c.state.rows[0].status == "" && frame(c).screen == .Assessment)
	testing.expect(t, c.state.notice == "Could not save change. Check your marks and try again. disk full")
	f.disk_error = false
	for _ in 0..<3 { select_row(c, "row-0") }
	testing.expect(t, f.builds == 2 && f.edits == 4 && !c.state.error)
	back(c)
	open_setup(c)
	drain_saves(c)
	testing.expect(t, f.persisted == 1 && frame(c).screen == .Classes && !busy(c) && f.builds == 3)
	select_row(c, "row-0")
	deactivate(c)
	testing.expect(t, f.persisted == 0 && select_row(c, "row-0") == "" && f.edits == 5)
}

@(test)
generated_history_survives_arena_reuse :: proc(t: ^testing.T) {
	f: Fixture
	c := &f.c
	if !testing.expect(t, init(c,"")) { return }
	defer destroy(c)
	feature := test_feature(&f)
	feature.build = proc(owner: rawptr) -> (State,string) {
		fixture := (^Fixture)(owner)
		fixture.builds += 1
		state := initial_state(&fixture.c)
		state.rows = make([]Row,1)
		state.rows[0].id = fmt.aprintf("class-%d",fixture.builds)
		state.title = fmt.aprintf("2026-09-%02d",fixture.builds)
		return state,""
	}
	feature.select_row = proc(owner: rawptr, id: string) -> string {
		nav := &(^Fixture)(owner).c
		nav.date = nav.state.title
		frame(nav).course = id
		push(nav,.Dates).lesson = id
		return ""
	}
	register(c,feature,.Classes,.Dates)
	refresh(c)
	select_row(c,c.state.rows[0].id)
	refresh(c)
	refresh(c)
	testing.expect(t,frame(c).lesson == "class-1" && c.date == "2026-09-01")
	back(c)
	testing.expect(t,frame(c).course == "class-1" && c.date == "2026-09-01")
}
