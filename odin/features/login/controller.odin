package login

import "../../contracts"
import "../../shared/components/textinput"
import "core:unicode/utf8"

// Pass credentials by value. Post completion to the UI thread with the original
// request id. The owner must join or detach workers before freeing the component.
Options :: struct {
	data: rawptr,
	login: proc(data: rawptr, code: [6]u8, request: u64),
	cancel: contracts.Callback,
	server: proc(data: rawptr) -> string,
	save_server: proc(data: rawptr, value: string) -> string,
}

Component :: struct {
	options: Options,
	code: [6]u8,
	length: int,
	busy, closed, settings, error, modal: bool,
	request: u64,
	notice: [1024]u8,
	notice_len: int,
	changed: contracts.Callback,
	subscriber: rawptr,
	server: textinput.Input,
	pressed: Control,
	down_ms: u64,
}

refresh :: proc(c: ^Component) {
	if !c.closed && c.changed != nil { c.changed(c.subscriber) }
}

subscribe :: proc(owner: rawptr, changed: contracts.Callback, data: rawptr) {
	c := cast(^Component)owner
	c.changed, c.subscriber = changed, data
}

message :: proc(c: ^Component, value: string, error: bool) {
	c.notice_len = copy(c.notice[:], transmute([]u8)value)
	for c.notice_len > 0 && !utf8.valid_string(string(c.notice[:c.notice_len])) { c.notice_len -= 1 }
	c.error = error
	refresh(c)
}

inform :: proc(c: ^Component, value: string) {
	if !c.closed { message(c, value, false) }
}

fail :: proc(c: ^Component, value: string) {
	if c.closed { return }
	c.busy = false
	message(c, value, true)
}

digit :: proc(c: ^Component, value: string) {
	if c.closed || c.busy || c.settings || c.length == 6 || len(value) != 1 || value[0] < '0' || value[0] > '9' { return }
	c.code[c.length] = value[0]
	c.length += 1
	inform(c, "")
}

clear :: proc(c: ^Component) {
	if c.closed || c.busy { return }
	c.code, c.length = {}, 0
	inform(c, "")
}

erase :: proc(c: ^Component) {
	if c.closed || c.busy || c.settings || c.length == 0 { return }
	c.length -= 1
	c.code[c.length] = 0
	inform(c, "")
}

submit :: proc(owner: rawptr) -> string {
	c := cast(^Component)owner
	if c.closed || c.busy || c.settings || c.length != 6 || c.options.login == nil { return "" }
	c.pressed = .None
	c.busy = true
	c.request += 1
	inform(c, "")
	if !c.closed { c.options.login(c.options.data, c.code, c.request) }
	return ""
}

complete :: proc(c: ^Component, request: u64, error: string) {
	if c.closed || !c.busy || c.request != request || c.length == 0 { return }
	if error != "" { fail(c, error); return }
	// Successful handoff stays gated until the host replaces this route.
	c.code, c.length = {}, 0
	refresh(c)
}

open_setup :: proc(owner: rawptr) -> string {
	c := cast(^Component)owner
	if !c.closed && !c.busy {
		c.settings = true
		inform(c, "")
	}
	return ""
}

back :: proc(owner: rawptr) -> string {
	c := cast(^Component)owner
	if !c.closed && !c.busy {
		if c.modal { c.modal = false } else { c.settings = false }
		c.pressed = .None
		inform(c, "")
	}
	return ""
}

dismiss :: proc(owner: rawptr) { inform(cast(^Component)owner, "") }
header :: proc(owner: rawptr) -> string { return "" }
page :: proc(owner: rawptr, index: int) -> string { return "" }
home :: back

deactivate :: proc(owner: rawptr) {
	c := cast(^Component)owner
	if c.closed { return }
	options := c.options
	c^ = {closed=true}
	if options.cancel != nil { options.cancel(options.data) }
}

presenter :: proc(c: ^Component) -> contracts.Presenter {
	return {c,snapshot,subscribe,home,back,header,submit,open_setup,page,dismiss,deactivate}
}

snapshot :: proc(owner: rawptr) -> contracts.State {
	c := cast(^Component)owner
	result := contracts.State{
		owner=c, screen="login", hide_header=true, hide_left_rail=true,
		hide_footer=true, page_count=1, notice=string(c.notice[:c.notice_len]),
		error=c.error, compose_body=compose,
		right_rail_actions=empty_rail[:0],
	}
	if c.settings {
		result.screen, result.title = "login_setup", "Device Setup"
		result.hide_header, result.hide_left_rail, result.can_back = false, false, true
	}
	return result
}

@(private)
empty_rail: [1]contracts.Rail_Action
