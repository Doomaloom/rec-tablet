package navigation

import "../contracts"
import "../platform/queue"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"

Edit_Callback :: contracts.Edit_Callback
Edit :: struct {
	row: Row,
	button: contracts.Button_Update,
	save: queue.Run,
	payload: [queue.Payload_Size]byte,
	size: int,
}

subscribe_edits :: proc(c: ^Controller, fn: Edit_Callback, owner: rawptr) {
	c.on_edit, c.edit_owner = fn, owner
}

enable_async_saves :: proc(c: ^Controller, store: rawptr) -> bool {
	if c.closed { return false }
	if c.async { return c.store == store }
	c.store = store
	c.async = queue.start(&c.writes, store, finish_write, c)
	return c.async
}

pump :: proc(c: ^Controller) {
	if c.async { queue.pump(&c.writes) }
}

drain_saves :: proc(c: ^Controller) {
	if c.async { queue.drain(&c.writes) }
}

finish_write :: proc(o: rawptr, err: string) {
	c := (^Controller)(o)
	if c.closed { return }
	if err != "" && c.save_error == "" {
		c.save_error = fmt.bprintf(c.save_buf[:], "Could not save change. Check your marks and try again. %s", err)
	}
	if queue.pending(&c.writes) != 0 { return }
	action := c.waiting
	c.waiting = {}
	if c.save_error != "" {
		message := c.save_error
		c.save_error = ""
		build(c)
		fail(c, message)
		return
	}
	if action.kind != .None { dispatch(c, action) }
}

quick_edit :: proc(c: ^Controller, f: Feature, id: string) -> (bool, string) {
	edit: Edit
	ok: bool
	{
		context.allocator = virtual.arena_allocator(&c.screens[c.current])
		edit, ok = f.prepare(f.owner, id)
	}
	if !ok { return false, "" }
	if edit.save != nil {
		if edit.size < 0 || edit.size > len(edit.payload) { return true, fail(c, "Invalid save size") }
		if c.async {
			if !queue.submit(&c.writes, edit.save, edit.payload[:edit.size]) {
				return true, fail(c, "Save queue full. Try again.")
			}
		} else {
			err: string
			{
				context.user_ptr = c.store
				err = edit.save(edit.payload[:edit.size])
			}
			if err != "" { return true, fail(c, err) }
		}
	}
	had_notice := c.state.notice != ""
	saved(c)
	for &row in c.state.rows {
		if row.id == edit.row.id { row = edit.row; break }
	}
	if c.on_edit != nil { c.on_edit(c.edit_owner, edit.button) }
	if c.on_edit == nil || had_notice { changed(c) }
	return true, ""
}

select_row :: proc(c: ^Controller, id: string) -> string {
	if c.closed || busy(c) { return "" }
	route := frame(c).screen
	f := c.features[route]
	if f.prepare != nil && (c.async || c.on_edit != nil) {
		handled, err := quick_edit(c, f, id)
		if handled { return err }
	}
	for row in c.state.rows {
		if row.id == id && !row.disabled { return dispatch(c, {kind = .Select, arg = id}) }
	}
	if (route == .Timed_Laps && (strings.has_prefix(id, "timed-digit:") || id == "timed-clear")) ||
	   (route == .Timed_Heat && strings.has_prefix(id, "timed-lap:")) {
		return dispatch(c, {kind = .Select, arg = id})
	}
	return ""
}

choose :: proc(o: rawptr, id: string) -> string { return select_row((^Controller)(o), id) }
listen_edits :: proc(o: rawptr, fn: Edit_Callback, owner: rawptr) {
	subscribe_edits((^Controller)(o), fn, owner)
}
