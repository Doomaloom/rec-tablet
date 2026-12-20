package card

import "../../ui/layout"
import "../../ui/theme"
import "../design"

Variant :: enum { Default, Subtle, Plain, Interactive }

draw :: proc(s: layout.Surface, b: layout.Rect, variant: Variant = .Default, pressed: bool = false) -> layout.Rect {
	border: u32 = theme.Line
	switch variant {
	case .Plain: return b
	case .Subtle:
		design.panel(s, b, theme.Background, border, theme.Card_Radius, 1)
		return layout.inset(b, 16)
	case .Interactive:
		if pressed { border = theme.Action_Hover }
	case .Default:
	}
	shadow := b
	shadow.y += 2
	design.panel(s, shadow, theme.alpha(theme.Focus, 13), 0, theme.Card_Radius, 0)
	design.panel(s, b, theme.Surface, border, theme.Card_Radius, 2)
	return layout.inset(b, 24)
}
