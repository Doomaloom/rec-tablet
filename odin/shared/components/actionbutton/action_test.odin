package actionbutton
import "core:testing"
import "../../ui/layout"
import "../../ui/button"
import "../../../platform/gles"

@(test)
danger :: proc(t: ^testing.T) {
	r := new(gles.Renderer)
	defer free(r)
	draw(layout.Surface{r=r},{0,0,120,44},"",{variant=.Danger})
	testing.expect(t,r.vertices[0].color == [4]u8{173,35,46,255})
}

@(test)
outline :: proc(t: ^testing.T) {
	o := appearance({variant=.Outline})
	a := button.style(o)
	testing.expect(t,a.border == 1 && a.stroke == 0x577991ff)
	testing.expect(t,o.size == 14 && appearance({size=.Small}).size == 14 && appearance({size=.Large}).size == 16)
	r := new(gles.Renderer)
	defer free(r)
	draw(layout.Surface{r=r},{0,0,120,44},"",{variant=.Outline})
	testing.expect(t,r.vertices[0].x == 4 && r.vertices[0].y == 4 && r.vertices[4].x == 5)
}

@(test)
disabled_opacity :: proc(t: ^testing.T) {
	for variant in ([2]Variant{.Ghost,.Outline}) {
		a := button.style(appearance({variant=variant, disabled=true}))
		testing.expect(t,a.fill & 255 == 0 && a.ink == 0x00365a99)
		if variant == .Outline {
			testing.expect(t,a.border == 1 && a.stroke == 0x577991ff)
		} else { testing.expect(t,a.border == 0) }
	}
	a := button.style(appearance({variant=.Danger, disabled=true}))
	testing.expect(t,a.fill == 0xad232e99 && a.ink == 0xffffff99)
}
