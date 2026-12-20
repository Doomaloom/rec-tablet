package background

import "../../shared/ui/layout"
import "../../shared/ui/theme"

draw :: proc(s: layout.Surface) {
	layout.panel(s, layout.screen(), theme.Background, 0, 0, 0)
}
