package navigation

import "../contracts"
import "../domain"
import "../platform/queue"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"

Route :: enum {
	Classes, Dates, Class, Attendance, Lesson_Plan, Lesson_Plan_Detail,
	Skills, Skill_Swimmers, Multi_Group_Count, Multi_Student, Multi_Selection,
	Multi_Assessment, Class_Assessment, Timed_Laps, Timed_Heat, Attempts,
	Assessment, Feedback_Swimmers, Feedback, Feedback_Detail, Feedback_Subskills,
	Maintenance,
}
routes := [Route]string{
	.Classes = "classes", .Dates = "dates", .Class = "class", .Attendance = "attendance", .Lesson_Plan = "lesson_plan", .Lesson_Plan_Detail = "lesson_plan_detail",
	.Skills = "skills", .Skill_Swimmers = "skill_swimmers", .Multi_Group_Count = "multi_group_count", .Multi_Student = "multi_student", .Multi_Selection = "multi_selection",
	.Multi_Assessment = "multi_assessment", .Class_Assessment = "class_assessment", .Timed_Laps = "timed_laps", .Timed_Heat = "timed_heat", .Attempts = "attempts",
	.Assessment = "assessment", .Feedback_Swimmers = "feedback_swimmers", .Feedback = "feedback", .Feedback_Detail = "feedback_detail", .Feedback_Subskills = "feedback_subskills",
	.Maintenance = "maintenance",
}

Parameters :: struct {
	course, lesson, person, skill, level, version, attempt, plan_row: string,
	review: bool,
}
Frame :: struct {
	screen: Route,
	page: int,
	using params: Parameters,
}
Row :: contracts.Row
State :: contracts.State

Feature :: struct {
	owner: rawptr,
	build: proc(rawptr) -> (State, string),
	select_row, mark: proc(rawptr, string) -> string,
	header, submit: contracts.Action,
	prepare: proc(rawptr, string) -> (Edit, bool),
}

History :: struct {
	frames: [64]Frame,
	count: int,
	overflow: bool,
}

Controller :: struct {
	features: [Route]Feature,
	history: History,
	date: string,
	state: State,
	closed: bool,
	changed: contracts.Callback,
	subscriber: rawptr,
	on_edit: Edit_Callback,
	edit_owner: rawptr,
	writes: queue.Queue,
	async: bool,
	store: rawptr,
	waiting: Action,
	save_error: string,
	save_buf, notice: [2048]byte,
	screens: [2]virtual.Arena,
	strings: map[string]string,
	current: int,
}

init :: proc(c: ^Controller, date: string) -> bool {
	c^ = {date = date}
	reset(c)
	if virtual.arena_init_growing(&c.screens[0], 1<<20) != nil { return false }
	if virtual.arena_init_growing(&c.screens[1], 1<<20) != nil {
		virtual.arena_destroy(&c.screens[0])
		return false
	}
	c.strings = make(map[string]string)
	c.date = frame_store(c,date)
	return true
}

// Intern repeated route identifiers once for the mounted session.
frame_store :: proc(c: ^Controller, text: string) -> string {
	if text == "" { return "" }
	if stored, ok := c.strings[text]; ok { return stored }
	stored := strings.clone(text,c.strings.allocator)
	c.strings[stored] = stored
	return stored
}

destroy :: proc(c: ^Controller) {
	deactivate(c)
	for _, text in c.strings { delete(text,c.strings.allocator) }
	delete(c.strings)
	for &arena in c.screens { virtual.arena_destroy(&arena) }
	c.state = {}
}

register :: proc(c: ^Controller, feature: Feature, aliases: ..Route) {
	for route in aliases { c.features[route] = feature }
}

frame :: proc(c: ^Controller) -> ^Frame {
	return &c.history.frames[c.history.count-1]
}

reset :: proc(c: ^Controller) {
	c.history = {count = 1}
}

pop :: proc(c: ^Controller) {
	if c.history.count > 1 { c.history.count -= 1 }
}

push :: proc(c: ^Controller, route: Route) -> ^Frame {
	if c.history.count == len(c.history.frames) {
		c.history.overflow = true
		return frame(c)
	}
	next := Frame{screen = route, params = frame(c).params}
	c.history.frames[c.history.count] = next
	c.history.count += 1
	return frame(c)
}

initial_state :: proc(c: ^Controller) -> State {
	return {screen = routes[frame(c).screen], title = "My Classes", can_back = c.history.count > 1,
	        page_count = 1, page_size = 6}
}

paginate :: proc(c: ^Controller, state: ^State, rows: []Row) {
	size := max(1, state.page_size)
	state.row_count = len(rows)
	state.page_count = max(1, (len(rows)+size-1)/size)
	state.page = clamp(frame(c).page, 0, state.page_count-1)
	frame(c).page = state.page
	start := state.page * size
	state.rows = rows[start:min(start+size, len(rows))]
}

append_primary_info :: proc(state: ^State, text: string) {
	value := strings.trim_space(text)
	if value == "" { return }
	if state.primary_info == "" { state.primary_info = value; return }
	state.primary_info = fmt.aprintf("%s · %s", state.primary_info, value)
}

progress_text :: proc(p: domain.Progress) -> string {
	if p.complete { return "Complete · 3/3" }
	return fmt.aprintf("%d/3 successful attempts", p.successes)
}

progress_marks :: proc(p: domain.Progress) -> string {
	marks := [4]string{"", "✓", "✓✓", "✓✓✓"}
	return marks[clamp(p.successes, 0, 3)]
}

changed :: proc(c: ^Controller) {
	if !c.closed && c.changed != nil { c.changed(c.subscriber) }
}

fail :: proc(c: ^Controller, err: string) -> string {
	if err == "" || c.closed { return "" }
	if len(err) > len(c.notice) { return fail(c, "Operation failed (message too long)") }
	n := copy(c.notice[:], transmute([]byte)err)
	c.state.notice, c.state.error = string(c.notice[:n]), true
	changed(c)
	return c.state.notice
}

saved :: proc(c: ^Controller) {
	c.state.notice, c.state.error = "", false
}

// A dispatch can pass a row ID or another screen-owned value straight into
// history. Promote all live references before recycling either screen arena.
retain_history :: proc(c: ^Controller) {
	c.date = frame_store(c,c.date)
	for &f in c.history.frames[:c.history.count] {
		f.course = frame_store(c,f.course)
		f.lesson = frame_store(c,f.lesson)
		f.person = frame_store(c,f.person)
		f.skill = frame_store(c,f.skill)
		f.level = frame_store(c,f.level)
		f.version = frame_store(c,f.version)
		f.attempt = frame_store(c,f.attempt)
		f.plan_row = frame_store(c,f.plan_row)
	}
}

// Build in the inactive arena. Leave the displayed state untouched on error.
build :: proc(c: ^Controller) -> string {
	if c.closed { return "" }
	feature := c.features[frame(c).screen]
	if feature.build == nil { return "Unknown swimming route" }
	retain_history(c)
	next := 1-c.current
	virtual.arena_free_all(&c.screens[next])
	context.allocator = virtual.arena_allocator(&c.screens[next])
	state, err := feature.build(feature.owner)
	if err != "" { return err }
	if c.state.error { state.notice, state.error = c.state.notice, true }
	c.current, c.state = next, state
	return ""
}

Action :: struct {
	kind: enum {None, Home, Back, Setup, Page, Header, Submit, Select, Mark, Custom, Refresh},
	arg: string,
	direction: int,
	callback: contracts.Action,
	owner: rawptr,
}

apply :: proc(c: ^Controller, a: Action) -> string {
	f := c.features[frame(c).screen]
	switch a.kind {
	case .Home: reset(c)
	case .Back: pop(c)
	case .Setup: reset(c); push(c, .Maintenance)
	case .Page:
		cur := frame(c)
		cur.page = clamp(cur.page+a.direction, 0, max(0, c.state.page_count-1))
	case .Header: if f.header != nil { return f.header(f.owner) }
	case .Submit: if f.submit != nil { return f.submit(f.owner) }
	case .Select: if f.select_row != nil { return f.select_row(f.owner, a.arg) }
	case .Mark: if f.mark != nil { return f.mark(f.owner, a.arg) }
	case .Custom: if a.callback != nil { return a.callback(a.owner) }
	case .Refresh, .None:
	}
	return ""
}

dispatch :: proc(c: ^Controller, action: Action) -> string {
	if c.closed || busy(c) { return "" }
	if c.async && queue.pending(&c.writes) != 0 {
		c.waiting = action
		c.waiting.arg = strings.clone(action.arg, virtual.arena_allocator(&c.screens[c.current]))
		return ""
	}
	before, date := c.history, c.date
	err := apply(c, action)
	if c.closed { return "" }
	if c.history.overflow { err = "Navigation history full" }
	if err == "" { err = build(c) }
	if err != "" {
		c.history, c.date = before, date
		return fail(c, err)
	}
	changed(c)
	return ""
}

busy :: proc(c: ^Controller) -> bool { return c.waiting.kind != .None || c.save_error != "" }
run :: proc(c: ^Controller, fn: contracts.Action, owner: rawptr) -> string {
	return dispatch(c, {kind = .Custom, callback = fn, owner = owner})
}
refresh :: proc(c: ^Controller) -> string { return dispatch(c, {kind = .Refresh}) }
mark :: proc(c: ^Controller, status: string) -> string { return dispatch(c, {kind = .Mark, arg = status}) }
home :: proc(o: rawptr) -> string { return dispatch((^Controller)(o), {kind = .Home}) }
back :: proc(o: rawptr) -> string { return dispatch((^Controller)(o), {kind = .Back}) }
header :: proc(o: rawptr) -> string { return dispatch((^Controller)(o), {kind = .Header}) }
submit :: proc(o: rawptr) -> string { return dispatch((^Controller)(o), {kind = .Submit}) }
open_setup :: proc(o: rawptr) -> string { return dispatch((^Controller)(o), {kind = .Setup}) }
page :: proc(o: rawptr, direction: int) -> string {
	return dispatch((^Controller)(o), {kind = .Page, direction = direction})
}
snapshot :: proc(o: rawptr) -> State { return (^Controller)(o).state }
subscribe :: proc(o: rawptr, fn: contracts.Callback, data: rawptr) {
	c := (^Controller)(o)
	c.changed, c.subscriber = fn, data
}
dismiss :: proc(o: rawptr) {
	c := (^Controller)(o)
	saved(c)
	changed(c)
}
deactivate :: proc(o: rawptr) {
	c := (^Controller)(o)
	c.closed = true
	c.changed, c.on_edit = nil, nil
	if c.async { queue.stop(&c.writes); c.async = false }
}
presenter :: proc(c: ^Controller) -> contracts.Presenter {
	return {c, snapshot, subscribe, home, back, header, submit, open_setup, page, dismiss, deactivate}
}
