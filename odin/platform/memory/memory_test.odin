package memory

import "core:testing"
import "core:mem/virtual"

@(test)
nested_lifetimes :: proc(t: ^testing.T) {
	m: Lifetimes
	if !testing.expect(t, init(&m)) { return }
	defer destroy(&m)
	session := new(int, m.session)
	screen := new(int, m.screen)
	session^ = 41
	screen^ = 42
	for i in 0..<100 {
		data := make([]byte, 256, m.frame)
		data[0] = u8(i)
		testing.expect(t, virtual.arena_total_used(&m.storage[0]) >= 256)
		reset_frame(&m)
		testing.expect(t, virtual.arena_total_used(&m.storage[0]) == 0 && screen^ == 42)
	}
	reset_screen(&m)
	testing.expect(t, virtual.arena_total_used(&m.storage[1]) == 0 && session^ == 41)
	reset_session(&m)
	for &arena in m.storage { testing.expect(t, virtual.arena_total_used(&arena) == 0) }
}
