package gles

import "core:testing"

@(test)
quad_geometry :: proc(t: ^testing.T) {
	r := new(Renderer)
	defer free(r)
	rect(r, 5, 10, 12, 16, 20, 0x224488ff)
	rect(r, 5, 10, 0, 16, 20, 0x224488ff)
	testing.expect(t, r.count == 1)
	testing.expect(t, r.vertices[2] == Vertex{17,26,6,8,6,8,6,0,{34,68,136,255}})
}
