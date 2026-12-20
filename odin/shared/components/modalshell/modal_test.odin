package modalshell
import "core:testing"

@(test)
footer_and_close :: proc(t: ^testing.T) {
	r := regions(1200,800,56)
	testing.expect(t,r.panel.w == 992 && r.panel.h == 552)
	testing.expect(t,r.body.y+r.body.h < r.footer.y)
	testing.expect(t,dismisses(r,0,0) && dismisses(r,r.close.x,r.close.y))
	testing.expect(t,!dismisses(r,r.body.x,r.body.y))
}
