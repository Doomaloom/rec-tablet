// Persistent large-screen host. All entry points run on the main thread.
package app

import "../contracts"
import "../platform/sdl"
import "../shared/ui/layout"
import "../shared/ui/button"
import "../shared/ui/theme"
import "../shared/components/textinput"
import "internal/geometry"
import "background"
import "content"
import "footer"
import "header"
import "leftrail"
import "rightrail"

Hooks :: struct {
	select_row: proc(rawptr, string) -> string,
	subscribe_edits: proc(rawptr, contracts.Edit_Callback, rawptr),
	fullscreen: contracts.Callback,
	window: rawptr,
}

View :: struct {
	host: contracts.Presenter,
	hooks: Hooks,
	state: contracts.State,
	plan: geometry.Plan,
	pressed: int,
	now, ready_at, hold_at, next_tick: u64,
	dirty, closed, mounted, body_press: bool,
}

mount :: proc(v: ^View, p: contracts.Presenter, now: u64, hooks: Hooks = {}) {
	v^ = {host=p,hooks=hooks,now=now,pressed=-1}
	if p.subscribe != nil { p.subscribe(p.owner,render,v) }
	if hooks.subscribe_edits != nil { hooks.subscribe_edits(p.owner,update,v) }
	render(v)
}

close :: proc(v: ^View) {
	if v.closed { return }
	v.closed = true
	p := v.host
	if p.subscribe != nil { p.subscribe(p.owner,nil,nil) }
	if v.hooks.subscribe_edits != nil { v.hooks.subscribe_edits(p.owner,nil,nil) }
	if v.state.bind_title != nil { v.state.bind_title(v.state.owner,nil,nil) }
	if v.state.on_leave != nil { v.state.on_leave(v.state.owner) }
	if p.deactivate != nil { p.deactivate(p.owner) }
	v^ = {closed=true,pressed=-1}
}

render :: proc(owner: rawptr) {
	v := (^View)(owner)
	if v.closed { return }
	s := v.host.snapshot(v.host.owner)
	if v.state.bind_title != nil { v.state.bind_title(v.state.owner,nil,nil) }
	if !v.mounted || s.screen != v.state.screen {
		if v.state.on_leave != nil { v.state.on_leave(v.state.owner) }
		v.ready_at = v.now+120
	}
	v.state,v.mounted,v.dirty = s,true,true
	v.hold_at,v.pressed,v.body_press = 0,-1,false
	v.next_tick = v.now+s.body_interval_ms
	p := &v.plan
	p.count = 0
	leftrail.compose(p,&s,v.host)
	rightrail.compose(p,&s)
	header.compose(p,&s,v.host)
	content.compose(p,&s)
	footer.compose(p,&s,v.host)
	if s.notice != "" {
		geometry.add(p,{box={60,544,690,52},kind=.Dismiss,label=s.notice,
		                style={size=18,minimum=12,fill=s.error ? theme.Danger : theme.Ink}})
	}
	if s.bind_title != nil { s.bind_title(s.owner,set_title,v) }
}

set_title :: proc(owner: rawptr, title: string) {
	v := (^View)(owner)
	if v.closed { return }
	for &item in v.plan.items[:v.plan.count] {
		if item.kind == .Title && item.id == "title" { item.label = title; v.dirty = true }
	}
}

update :: proc(owner: rawptr, patch: contracts.Button_Update) {
	v := (^View)(owner)
	if v.closed { return }
	for &item in v.plan.items[:v.plan.count] {
		if item.kind != .Row || item.id != patch.id { continue }
		item.label,item.style.fill,item.style.ink,item.style.selected = patch.text,patch.fill,patch.ink,patch.selected
	}
	v.dirty = true
}

// The caller begins each frame with gles.begin using theme.Background.
draw :: proc(v: ^View, surface: layout.Surface) {
	if v.closed { return }
	v.dirty = false
	background.draw_rails(surface,&v.state)
	rightrail.draw(surface,&v.state)
	header.draw(surface,&v.state)
	row_index := 0
	for item,i in v.plan.items[:v.plan.count] {
		if item.kind == .Dismiss { continue }
		if item.kind == .Title { header.draw_title(surface,item,item.hold != nil && i == v.pressed); continue }
		style := item.style
		style.pressed = i == v.pressed
		if item.kind == .Row && v.state.draw_row != nil {
			v.state.draw_row(surface,item.box,v.state.rows[row_index],style.pressed)
			row_index += 1
			continue
		}
		// Live edits can add or clear a status colour without rebuilding the plan.
		if item.kind == .Row && style.fill == 0 { style.selectable = true }
		button.draw(surface,item.box,item.label,style)
	}
	content.draw(surface,&v.state)
	if v.state.compose_overlay != nil { v.state.compose_overlay(v.state.owner,surface) }
	if n := v.plan.count; n > 0 && v.state.compose_overlay == nil {
		last := v.plan.items[n-1]
		if last.kind == .Dismiss { button.draw(surface,last.box,last.label,last.style) }
	}
}

ready :: proc(v: ^View, now: u64) -> bool { return !v.closed && now >= v.ready_at }

activate :: proc(v: ^View, item: geometry.Control) {
	p := v.host
	switch item.kind {
	case .Row: if v.hooks.select_row != nil { v.hooks.select_row(p.owner,item.id) }
	case .Previous, .Next: if p.page != nil { p.page(p.owner,item.kind == .Next ? 1 : -1) }
	case .Action: if item.run != nil { item.run(item.owner) }
	case .Dismiss: if p.dismiss != nil { p.dismiss(p.owner) }
	case .Title:
	}
}

hit :: proc(v: ^View, e: sdl.Event) -> int {
	#reverse for item,i in v.plan.items[:v.plan.count] {
		if layout.contains(item.box,e.x,e.y) { return item.style.disabled ? -1 : i }
	}
	return -1
}

release :: proc(v: ^View) {
	v.pressed,v.hold_at,v.dirty = -1,0,true
}

body_deadline :: proc(v: ^View) -> u64 {
	if v.state.tick_body == nil { return 0 }
	if at := v.state.body_deadline_ms; at != nil { return at^ }
	if v.state.body_interval_ms == 0 { return 0 }
	return v.next_tick
}

tick :: proc(v: ^View, now: u64) {
	if v.closed { return }
	v.now = now
	if v.hold_at != 0 && now >= v.hold_at {
		item := v.plan.items[v.pressed]
		release(v)
		item.hold(item.owner)
		return
	}
	if at := body_deadline(v); at != 0 && now >= at {
		v.next_tick = now+v.state.body_interval_ms
		if v.state.tick_body(v.state.owner,now) { v.dirty = true }
	}
}

wait_time :: proc(v: ^View, now: u64) -> i32 {
	if v.closed { return -1 }
	if v.dirty { return 0 }
	deadline := v.hold_at
	if at := body_deadline(v); at != 0 && (deadline == 0 || at < deadline) { deadline = at }
	if deadline == 0 { return -1 }
	if deadline <= now { return 0 }
	return i32(min(deadline-now,2147483647))
}

handle :: proc(v: ^View, e: sdl.Event, now: u64) {
	if v.closed { return }
	v.now = now
	if e.kind == .Redraw { v.dirty = true; return }
	if e.kind == .Fullscreen {
		if v.hooks.fullscreen != nil { v.hooks.fullscreen(v.hooks.window); v.dirty = true }
		return
	}
	if e.kind == .Down && !ready(v,now) { return }
	if e.kind == .Move || e.kind == .Up {
		if v.body_press {
			if e.kind == .Up { v.body_press = false }
			if v.state.handle_body != nil { v.state.handle_body(v.state.owner,e,now); v.dirty = true }
			return
		}
		if v.pressed < 0 { return }
		if hit(v,e) != v.pressed { release(v); return }
		if e.kind == .Up {
			item := v.plan.items[v.pressed]
			held := v.hold_at != 0 && now >= v.hold_at
			release(v)
			if held { item.hold(item.owner) } else { activate(v,item) }
		}
		return
	}
	index := -1
	if e.kind == .Down { index = hit(v,e) }
	modal := v.state.compose_overlay != nil
	if (modal || index < 0 || v.plan.items[index].kind != .Dismiss) && v.state.handle_body != nil {
		if v.state.handle_body(v.state.owner,e,now) {
			v.body_press = e.kind == .Down
			v.dirty = true
			return
		}
	}
	if modal { return }
	p := v.host
	#partial switch e.kind {
	case .Down:
		if index < 0 { return }
		item := v.plan.items[index]
		v.pressed,v.dirty = index,true
		if item.hold != nil { v.hold_at = now+(item.hold_ms == 0 ? 3000 : item.hold_ms) }
	case .Setup: if p.open_setup != nil { p.open_setup(p.owner) }
	case .Back: if p.back != nil { p.back(p.owner) }
	case .Enter: if v.state.can_submit && p.submit != nil { p.submit(p.owner) }
	case .Text, .Edit:
		input := v.state.input
		if input == nil || !input.focused || input.disabled { return }
		if e.kind == .Text {
			event := e
			textinput.insert(input,sdl.input(&event))
		} else { textinput.edit(input,textinput.Key(e.key)) }
		v.dirty = true
	}
}
