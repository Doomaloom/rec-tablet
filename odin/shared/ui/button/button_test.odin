package button
import "core:testing"
import "../theme"

@(test)
selection :: proc(t: ^testing.T) {
	testing.expect(t,style({selectable=true,selected=true}).fill == theme.Action_Hover)
	testing.expect(t,style({disabled=true,selected=true}).ink == theme.Muted)
	testing.expect(t,style({outlined=true,focused=true}).border == 3)
}

@(test)
interaction_colors :: proc(t: ^testing.T) {
	testing.expect(t,style({pressed=true}).fill == theme.Action_Hover)
	testing.expect(t,style({pressed=true,fill=theme.Danger}).fill == theme.Danger_Hover)
	testing.expect(t,style({pressed=true,fill=theme.Rail_Item}).fill == theme.Rail_Hover)
	testing.expect(t,style({pressed=true,disabled=true,fill=theme.Rail_Item}).fill == theme.Rail)
	testing.expect(t,style({selectable=true}).stroke == theme.Line)
	testing.expect(t,style({selectable=true,pressed=true}).fill == theme.Wash)
	testing.expect(t,style({selectable=true,focused=true}).stroke == theme.Focus)
}
