package background

import "../../contracts"
import "../../shared/ui/layout"
import "../../shared/ui/theme"

draw :: proc(s: layout.Surface) {
	layout.panel(s, layout.screen(), theme.Background, 0, 0, 0)
}

draw_rails :: proc(surface: layout.Surface, s: ^contracts.State) {
	width :: layout.Content_Inset - layout.Gap/2
	if !s.hide_left_rail && (raw_data(s.left_rail_actions) == nil || len(s.left_rail_actions) > 0) {
		layout.panel(surface,{0,0,width,theme.Height},theme.Rail,0,0,0)
	}
	if raw_data(s.right_rail_actions) == nil || len(s.right_rail_actions) > 0 {
		layout.panel(surface,{theme.Width-width,0,width,theme.Height},theme.Rail,0,0,0)
	}
}
