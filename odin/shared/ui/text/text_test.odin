package text
import "core:testing"
import "../../../platform/fonts"
import "../../../platform/gles"
import "../layout"

@(test)
wrapping :: proc(t: ^testing.T) {
	r := new(gles.Renderer)
	defer free(r)
	c := new(fonts.Cache)
	defer free(c)
	if err := fonts.init(c,r); err != "" { testing.expect(t,false,err); return }
	defer fonts.destroy(c)
	s := layout.Surface{r,c}
	w := fonts.measure(c,"José",20)
	lines := fit(s,{0,0,w,100},"José José",{size=20})
	testing.expect(t,lines.count == 2 && lines.rows[1] == "José" && !lines.truncated)
	split := fit(s,{0,0,w,100},"JoséJosé",{size=20,max_lines=1})
	testing.expect(t,split.rows[0] == "José" && split.truncated)
	shrunk := fit(s,{0,0,w,20},"José",{size=20,minimum=12})
	testing.expect(t,shrunk.size < 20 && !shrunk.truncated)
	short := fit(s,{0,0,w,6},"José",{size=20,minimum=12})
	testing.expect(t,short.size == 12 && short.count == 1 && short.rows[0] == "José")
	narrow := fit(s,{0,0,14,30},"W",{size=20,minimum=20})
	testing.expect(t,narrow.count == 1 && narrow.truncated && narrow.rows[0] == "")
}
