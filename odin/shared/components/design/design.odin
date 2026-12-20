package design

import "../../ui/layout"
import "../../ui/theme"

Gap :: 8
Target :: theme.Target
panel :: layout.panel

// Column consumes vertical space from the remaining content area.
take :: proc(area: ^layout.Rect, height: f32, gap: f32 = Gap) -> layout.Rect {
	box := area^
	box.h = clamp(height, 0, area.h)
	area.y += box.h+gap
	area.h = max(0, area.h-box.h-gap)
	return box
}
