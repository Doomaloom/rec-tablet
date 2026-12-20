package card

import "../../ui/layout"
import "../../ui/theme"
import "../design"

Variant :: enum { Default, Subtle, Plain, Interactive }

draw :: proc(s: layout.Surface, b: layout.Rect, variant: Variant = .Default, pressed: bool = false) -> layout.Rect {
	border := theme.alpha(theme.Navy, 51)
	switch variant {
	case .Plain: return b
	case .Subtle:
		design.panel(s, b, theme.Background, border, 16, 1)
		return layout.inset(b, 16)
	case .Interactive:
		if pressed { border = theme.Navy }
	case .Default:
	}
	shadow := b
	shadow.y += 3
	design.panel(s, shadow, theme.alpha(theme.Navy, 20), 0, theme.Card_Radius, 0)
	design.panel(s, b, theme.White, border, theme.Card_Radius, 2)
	return layout.inset(b, 24)
}
