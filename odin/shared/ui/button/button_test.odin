package button
import "core:testing"
import "../theme"

@(test)
selection :: proc(t: ^testing.T) {
	testing.expect(t,style({selectable=true,selected=true}).fill == theme.Navy)
	testing.expect(t,style({disabled=true,selected=true}).ink == theme.alpha(theme.Navy,153))
	testing.expect(t,style({outlined=true,focused=true}).border == 3)
}
