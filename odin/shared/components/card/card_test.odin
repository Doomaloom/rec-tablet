package card
import "core:testing"
import "../../ui/layout"
import "../../../platform/gles"

@(test)
padding :: proc(t: ^testing.T) {
	r := new(gles.Renderer)
	defer free(r)
	s := layout.Surface{r=r}
	b := layout.Rect{0,0,128,128}
	testing.expect(t,draw(s,b,.Plain) == b && r.count == 0)
	testing.expect(t,draw(s,b,.Subtle) == layout.inset(b,16))
	testing.expect(t,draw(s,b) == layout.inset(b,24))
}
