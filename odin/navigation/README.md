# Swimming navigation and app host

Keep the controller, feature owners, view and store at stable addresses for the mounted session. Initialize on the UI thread with a session allocator and the local date. A typical setup inside a procedure returning an error string is

```odin
if !navigation.init(c, date) { return "Screen memory unavailable" }
defer navigation.destroy(c)
navigation.register(c, classes, .Classes, .Dates, .Class)
navigation.register(c, attendance, .Attendance)
if !navigation.enable_async_saves(c, store) { return "Save worker unavailable" }
if err := navigation.refresh(c); err != "" { return err }
app.mount(v, navigation.presenter(c), sdl.ticks(), {
    select_row = navigation.choose,
    subscribe_edits = navigation.listen_edits,
    fullscreen = sdl.toggle_fullscreen,
    window = window,
})
defer app.close(v)
```

The host calls `app.handle(v, event, now)` for each SDL event and `app.tick(v, now)` followed by `navigation.pump(c)` on each loop. Pass monotonic SDL milliseconds. When `v.dirty` is true, call `app.draw(v, surface)` between GLES begin and end, then swap. Use `app.wait_time(v, now)` for idle sleep. While `queue.pending(&c.writes) > 0`, cap that timeout at 16 ms, including the indefinite value −1, so completions are delivered without another touch. The worker never calls the presenter. Enable SDL text events while editing. SDL translates Escape and Alt+Left to Back, Ctrl+Shift+M to Setup and F11 to Fullscreen.

## Screens and input

Return a state based on `navigation.initial_state(c)` from the feature's build callback. Set `state.owner` to the feature. Use `navigation.paginate(c, &state, rows)` for six visible rows by default. The host draws these automatically and dispatches their IDs. Set `columns` for a row-major grid. Row holds use `hold_owner` if supplied, otherwise the state owner. The default hold duration is 3000 ms. Leaving a control cancels activation. The first 120 ms after changing screens suppress new touches.

For a custom body, keep bounds on the feature and assign callbacks during build, after setting header, footer and paging fields. For example

```odin
feature.box = contracts.body_rect(&state)
state.owner = feature
state.compose_body = draw_body
state.handle_body = handle_body
state.input = &feature.input
```

```odin
draw_body :: proc(owner: rawptr, surface: layout.Surface) {
    f := (^Feature)(owner)
    textinput.draw(surface, f.box, &f.input, "Server URL")
}

handle_body :: proc(owner: rawptr, event: sdl.Event, now: u64) -> bool {
    f := (^Feature)(owner)
    if event.kind != .Down { return false }
    f.input.focused = layout.contains(f.box, event.x, event.y)
    return f.input.focused
}
```

A consumed Down routes Move and Up to that feature. Unconsumed text and editing keys go to the focused input. A non-nil `compose_overlay` draws last and captures input, so handle modal keys explicitly. Set `tick_body` and `body_interval_ms` for a timer. Return true to redraw. A title binding receives an update callback with an explicit data pointer, and nil on detach. Keep title strings valid until replaced. `on_leave` runs on screen changes and close.

## Ownership and saves

Build uses alternating screen arenas. Allocate rows and derived labels with the current allocator. The previous state survives failed builds. Keep feature objects, persistent selections and callbacks session-owned. History and date strings are interned before arena reuse. Use `frame_store(c, value)` for temporary values that might expire before the next build. Never retain a stack slice in a returned state. Build cannot change the current route. Change history with push, pop or reset inside an action. Use `navigation.run` for custom actions such as logout so pending saves finish first. A failed action restores history and date. History holds 64 frames. The shell reserves 128 visible controls including rails and header.

Prepare edits on the UI thread. Return an explicit row, button patch and optional save procedure with a byte count and up to 1024 inline bytes. Encode values directly, including string contents. Pointers and string or slice headers would still reference borrowed storage. A nil save applies only the local edit. The worker receives the store through `context.user_ptr`. Its allocators are scratch and reset after each job. Copy persistent results elsewhere. A callback may return a scratch error, copied into the completion slot before reset.

The queue retains up to 128 commands including undelivered results. Overflow rejects the edit before painting. Each accepted write runs in order. The first queued navigation action waits until the batch completes. Any failure discards that action, reloads persisted state and reports the first error. `drain_saves` delivers callbacks synchronously and leaves the worker available. Closing the view deactivates the controller and joins the worker before the store or session is released. The worker and UI must never simultaneously access a store that lacks synchronization.
