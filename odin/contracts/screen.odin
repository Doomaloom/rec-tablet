package contracts

import "../shared/ui/layout"
import "../platform/sdl"
import "../shared/components/textinput"
import "../shared/ui/button"

Split_Header_Height :: 52
Action :: proc(owner: rawptr) -> string
Callback :: proc(owner: rawptr)

Button_Update :: struct {
	id, text: string,
	fill, ink: u32,
	selected: bool,
}
Row :: struct {
	id, label, status: string,
	disabled, selected: bool,
	data: rawptr,
	fill: u32,
	progress_segments, success_checks, progress_value, progress_total: int,
	on_hold: Callback,
	hold_owner: rawptr,
	hold_ms: u64,
}
Rail_Action :: struct {
	id, label: string,
	run: Action,
	fill, ink: u32,
	font_size: int,
	icon: button.Icon,
}
Header_Action :: struct {
	label: string,
	run: Action,
	fill, ink: u32,
	font_size: int,
}
Header_Switch_Option :: struct { label: string, selected: bool, run: Action }
Split_Header :: struct { left, right: string }

// A frame borrows strings, callbacks and collections from the mounted presenter.
// A non-nil empty rail hides default controls.
State :: struct {
	owner: rawptr,
	bind_title: proc(owner: rawptr, update: proc(rawptr, string), data: rawptr),
	primary_info_font_size: int,
	on_leave: Callback,
	primary_info: string,
	progress_in_body: bool,
	screen, title, empty, progress, notice, header_action, footer_action: string,
	error, can_back, can_submit: bool,
	page, page_count, row_count: int,
	rows: []Row,
	page_size, columns: int,
	always_show_page_position: bool,
	header_width: f32,
	hold_title: Callback,
	home_rail_action, back_rail_action: ^Rail_Action,
	left_rail_actions, right_rail_actions: []Rail_Action,
	header_actions: []Header_Action,
	header_switch: []Header_Switch_Option,
	header_title_font_size: int,
	header_start_fraction: f32,
	hide_left_rail: bool,
	split_header: ^Split_Header,
	fit_header, hide_header, hide_footer: bool,
	draw_row: proc(s: layout.Surface, box: layout.Rect, row: Row, pressed: bool),
	compose_body, compose_overlay: proc(owner: rawptr, s: layout.Surface),
	handle_body: proc(owner: rawptr, e: sdl.Event, now: u64) -> bool,
	tick_body: proc(owner: rawptr, now: u64) -> bool,
	body_interval_ms: u64,
	body_deadline_ms: ^u64, // Optional screen-owned one-shot deadline. Zero disarms it.
	input: ^textinput.Input,
}

Presenter :: struct {
	owner: rawptr,
	snapshot: proc(owner: rawptr) -> State,
	subscribe: proc(owner: rawptr, changed: Callback, data: rawptr),
	home, back, header, submit, open_setup: Action,
	page: proc(owner: rawptr, index: int) -> string,
	dismiss, deactivate: Callback,
}
