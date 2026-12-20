package design
import "core:testing"
import "../../ui/layout"

@(test)
column :: proc(t: ^testing.T) {
	b := layout.Rect{0,0,80,64}
	testing.expect(t,take(&b,12) == layout.Rect{0,0,80,12})
	testing.expect(t,b == layout.Rect{0,20,80,44})
}
