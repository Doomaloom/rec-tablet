package field
import "core:testing"
import "../../ui/layout"
import "../../../platform/gles"
import "../../../platform/fonts"

@(test)
reserve_message :: proc(t: ^testing.T) {
	r := new(gles.Renderer)
	defer free(r)
	c := new(fonts.Cache)
	defer free(c)
	if err := fonts.init(c,r); err != "" { testing.expect(t,false,err); return }
	defer fonts.destroy(c)
	s := layout.Surface{r,c}
	b := layout.Rect{0,0,300,100}
	body := draw(s,b,{label="✓",helper="helper",error="✓"})
	testing.expect(t,body == layout.Rect{0,26,300,50} && r.count == 4)
}
