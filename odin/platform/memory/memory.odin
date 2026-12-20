package memory

import "core:mem"
import "core:mem/virtual"

// Keep the initialized struct at a stable address. Each allocator borrows its
// arena. Reset only after all consumers of that lifetime have finished.
Lifetimes :: struct {
	frame, screen, session: mem.Allocator,
	storage: [3]virtual.Arena,
}

init :: proc(m: ^Lifetimes) -> bool {
	for &arena, i in m.storage {
		if virtual.arena_init_growing(&arena, 1<<20) != nil {
			for j in 0..<i { virtual.arena_destroy(&m.storage[j]) }
			return false
		}
	}
	m.frame = virtual.arena_allocator(&m.storage[0])
	m.screen = virtual.arena_allocator(&m.storage[1])
	m.session = virtual.arena_allocator(&m.storage[2])
	return true
}

reset_frame :: proc(m: ^Lifetimes) {
	free_all(m.frame)
}

reset_screen :: proc(m: ^Lifetimes) {
	reset_frame(m)
	free_all(m.screen)
}

reset_session :: proc(m: ^Lifetimes) {
	reset_screen(m)
	free_all(m.session)
}

destroy :: proc(m: ^Lifetimes) {
	for &arena in m.storage { virtual.arena_destroy(&arena) }
	m^ = {}
}
