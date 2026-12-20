package button

import "../theme"
import "../text"
import "../layout"
import "../../../platform/gles"

Icon :: enum { None, Backspace, Back, Next, Check, Close, Up, Down, Home, Logout }

Options :: struct {
	fill, ink: u32,
	size, minimum, max_lines: int,
	pressed, disabled, selected, outlined, selectable, focused: bool,
	icon: Icon,
	outline_ink: u32,
	disabled_opacity: u8,
	progress_value, progress_total, segments, checks: int,
}

Style :: struct { fill, ink, stroke: u32, border: f32 }

style :: proc(o: Options) -> Style {
	a := Style{fill=o.fill, ink=o.ink}
	if a.fill == 0 { a.fill = theme.Blue }
	if a.ink == 0 { a.ink = theme.White }
	if o.selected || o.outlined { a.stroke, a.border = theme.Navy, 2 }
	if o.outlined && o.outline_ink != 0 { a.stroke, a.border = o.outline_ink, 1 }
	if o.selectable {
		a = {theme.White, theme.Navy, theme.alpha(theme.Navy, 51), 1}
		if o.selected { a = {theme.Navy, theme.White, theme.Navy, 1} }
	}
	if o.pressed { a.fill = theme.opacity(a.fill, 225) }
	if o.focused { a.stroke, a.border = theme.Blue, 3 }
	if o.disabled {
		if o.disabled_opacity != 0 {
			a.fill = theme.opacity(a.fill, o.disabled_opacity)
			a.ink = theme.opacity(a.ink, o.disabled_opacity)
		} else {
			a = {theme.alpha(theme.Navy,25), theme.alpha(theme.Navy,153), 0, 0}
		}
	}
	return a
}

draw :: proc(s: layout.Surface, b: layout.Rect, label: string, o: Options) {
	a := style(o)
	layout.panel(s, b, a.fill, a.stroke, theme.Control_Radius, a.border)
	if o.icon != .None {
		icon(s, b, o.icon, a.ink)
		return
	}
	h := max(1, b.h-4)
	if o.selectable { h = min(6, h) }
	y := b.y+b.h-2-h
	if o.progress_total > 0 {
		width := b.w*f32(clamp(o.progress_value,0,o.progress_total))/f32(o.progress_total)
		gles.rect(s.r, b.x, y, width, h, theme.Control_Radius, theme.Green)
	} else {
		for i in 0..<clamp(o.segments,0,3) {
			part := layout.cell({b.x+2,y,b.w-4,h}, i, 3, 1, 2)
			gles.rect(s.r, part.x, y, part.w, h, theme.Control_Radius, theme.Green)
		}
	}
	body := layout.Rect{b.x+8, b.y+4, b.w-16, b.h-8}
	for _ in 0..<clamp(o.checks,0,3) {
		color: u32 = o.selected && !o.disabled ? theme.White : theme.Green
		icon(s, {body.x+body.w-22,b.y,22,b.h}, .Check, color)
		body.w -= 25
	}
	text.draw(s, body, label, {
		size=o.size > 0 ? o.size : 22, minimum=o.minimum,
		max_lines=o.max_lines == 0 ? 2 : o.max_lines,
		ink=a.ink, center=!o.selectable, bold=true,
	})
}

Segment :: [4]f32
icon :: proc(s: layout.Surface, b: layout.Rect, kind: Icon, ink: u32) {
	scale := min(32,b.w,b.h)/24
	if scale <= 0 { return }
	x, y := b.x+b.w/2-12*scale, b.y+b.h/2-12*scale
	strokes: []Segment
	switch kind {
	case .None: return
	case .Backspace:
		strokes = {{9,4,20,4},{20,4,22,6},{22,6,22,18},{22,18,20,20},
			{20,20,9,20},{9,20,2,12},{2,12,9,4},{12,9,18,15},{18,9,12,15}}
	case .Up: strokes = {{5,15,12,8},{12,8,19,15}}
	case .Down: strokes = {{5,9,12,16},{12,16,19,9}}
	case .Home:
		// The roof cutout shows the rail through the solid house.
		gles.rect(s.r,x+4*scale,y+10*scale,16*scale,12*scale,2*scale,ink)
		gles.rect(s.r,x+4*scale,y+9*scale,5*scale,5*scale,scale,ink)
		gles.rect(s.r,x+15*scale,y+9*scale,5*scale,5*scale,scale,ink)
		strokes = {{4,10,12,3},{12,3,20,10}}
	case .Logout:
		strokes = {{10,4,4,4},{4,4,4,20},{4,20,10,20},{13,7,18,12},{18,12,13,17},{8,12,18,12}}
	case .Back: strokes = {{15,5,8,12},{8,12,15,19}}
	case .Next: strokes = {{9,5,16,12},{16,12,9,19}}
	case .Check: strokes = {{4,12,9,17},{9,17,20,6}}
	case .Close: strokes = {{6,6,18,18},{6,18,18,6}}
	}
	thickness: f32 = 3
	#partial switch kind {
	case .Backspace: thickness=1.8
	case .Back,.Next,.Up,.Down: thickness=4.5
	case .Home: thickness=4.5
	}
	for p in strokes {
		gles.line(s.r, x+p[0]*scale, y+p[1]*scale, x+p[2]*scale, y+p[3]*scale,
			thickness*scale, ink)
	}
}
