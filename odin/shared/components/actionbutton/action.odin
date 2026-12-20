package actionbutton

import "../../ui/button"
import "../../ui/layout"
import "../../ui/theme"

Variant :: enum { Primary, Secondary, Outline, Danger, Ghost, Selectable }
Options :: struct {
	variant: Variant,
	size: enum { Medium, Small, Large },
	disabled, pressed, selected, focused: bool,
	icon: button.Icon,
}

appearance :: proc(o: Options) -> button.Options {
	a := button.Options{disabled=o.disabled, disabled_opacity=153, pressed=o.pressed && !o.disabled, selected=o.selected,
		focused=o.focused, icon=o.icon, size=14, minimum=12}
	switch o.size {
	case .Small, .Medium:
	case .Large: a.size = 16
	}
	switch o.variant {
	case .Primary: a.fill = theme.Accent
	case .Secondary: a.fill = theme.Action_Hover
	case .Danger: a.fill = theme.Danger
	case .Outline:
		a.fill, a.ink, a.outlined = a.pressed ? theme.Background : 0xffffff00, theme.Action_Hover, true
		a.outline_ink = theme.Border
	case .Selectable: a.selectable = true
	case .Ghost:
		a.fill, a.ink = a.pressed ? theme.Background : 0xffffff00, theme.Action_Hover
	}
	return a
}

draw :: proc(s: layout.Surface, b: layout.Rect, label: string, o: Options) {
	button.draw(s, layout.inset(b,4), label, appearance(o))
}
