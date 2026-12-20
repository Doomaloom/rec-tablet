package field

import "../../ui/layout"
import "../../ui/text"
import "../../ui/theme"
import "../design"

Options :: struct { label, helper, error: string }

// Return the remaining space for the caller's input or other control.
draw :: proc(s: layout.Surface, b: layout.Rect, o: Options) -> layout.Rect {
	body := b
	if o.label != "" {
		text.draw(s, design.take(&body, 18), o.label, {size=14, bold=true, ink=theme.Action_Hover})
	}
	if o.error != "" || o.helper != "" {
		body.h = max(0, body.h-16-design.Gap)
		box := layout.Rect{body.x, body.y+body.h+design.Gap, body.w, 16}
		if o.error != "" {
			text.draw(s, box, o.error, {size=12, bold=true, ink=theme.Danger})
		} else {
			text.draw(s, box, o.helper, {size=12, ink=theme.Muted})
		}
	}
	return body
}
