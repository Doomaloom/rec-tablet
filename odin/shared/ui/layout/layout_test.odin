package layout
import "core:testing"

@(test)
grid :: proc(t: ^testing.T) {
	b := cell({252,68,520,464},5,1,6)
	testing.expect(t,b == Rect{252,458,520,74})
	testing.expect(t,contains(b,252,458) && !contains(b,772,458))
	testing.expect(t,cell(b,1,1,1) == Rect{})
}
