package main

import "core:testing"
import "../features/login"

@(test)
earliest_deadline :: proc(t: ^testing.T) {
	c: login.Component
	d: Demo
	testing.expect(t, wait_time(&c,&d,100) == -1)
	c.pressed = .Clear
	d.pending, d.due = 1,350
	testing.expect(t, wait_time(&c,&d,100) == 250)
	testing.expect(t, wait_time(&c,&d,400) == 0)
	d.due = 5000
	testing.expect(t, wait_time(&c,&d,100) == 2900)
}
