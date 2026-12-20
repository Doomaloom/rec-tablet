package text

import "../layout"
import "../theme"
import "../../../platform/fonts"
import "../../../platform/gles"
import "core:math"

Options :: struct {
	size, minimum, max_lines: int,
	ink: u32,
	bold, center: bool,
}

Lines :: struct {
	rows: [48]string,
	count, size: int,
	step: f32,
	truncated: bool,
}

// Break at word boundaries first. A single oversized word may split at
// a UTF-8 codepoint boundary. Each returned string borrows the input.
fit :: proc(s: layout.Surface, b: layout.Rect, value: string, o: Options) -> Lines {
	size := o.size > 0 ? o.size : theme.Body_Size
	minimum := o.minimum > 0 ? min(size, o.minimum) : size
	for {
		lines := Lines{size = size, step = f32(size)*1.18}
		limit := min(len(lines.rows), int(b.h/lines.step))
		if size == minimum && b.h > 0 { limit = max(1, limit) }
		if o.max_lines > 0 { limit = min(limit, o.max_lines) }
		rest := value
		for len(rest) > 0 && lines.count < limit {
			for len(rest) > 0 && rest[0] == ' ' { rest = rest[1:] }
			if len(rest) == 0 { break }
			end, skip := len(rest), len(rest)
			last := 0
			for ch, i in rest {
				if ch != ' ' && ch != '\n' { continue }
				if fonts.measure(s.f, rest[:i], size, o.bold) > b.w {
					end, skip = i, i+1
					break
				}
				if ch == '\n' { end, skip = i, i+1; break }
				last = i
			}
			if fonts.measure(s.f, rest[:end], size, o.bold) > b.w {
				if last > 0 {
					end, skip = last, last+1
				} else {
					// Probe prefixes forward so a long unbroken value does not
					// require shaping every successively shorter suffix.
					for _, i in rest[:end] {
						if i == 0 { continue }
						if fonts.measure(s.f, rest[:i], size, o.bold) > b.w { break }
						skip = i
					}
					if skip >= end {
						// Reserve the final row for the ellipsis alone.
						if size == minimum && fonts.measure(s.f, "…", size, o.bold) <= b.w {
							lines.count += 1
						}
						break
					}
					end = skip
					if end == 0 { break }
					skip = end
				}
			}
			lines.rows[lines.count] = rest[:end]
			lines.count += 1
			rest = rest[skip:]
		}
		lines.truncated = len(rest) != 0
		if !lines.truncated || size <= minimum { return lines }
		size -= 1
	}
}

previous :: proc(value: string, i: int) -> int {
	start := i-1
	for start > 0 && value[start]&0xc0 == 0x80 { start -= 1 }
	return start
}

draw :: proc(s: layout.Surface, b: layout.Rect, value: string, o: Options) {
	if len(value) == 0 || b.w <= 0 || b.h <= 0 { return }
	lines := fit(s, b, value, o)
	ink := o.ink != 0 ? o.ink : theme.Ink
	height := lines.step*f32(lines.count)
	if height > b.h { gles.clip(s.r, b.x, b.y, b.w, b.h) }
	defer if height > b.h { gles.unclip(s.r) }
	y := b.y+max(0,(b.h-height)/2+1)
	for line, i in lines.rows[:lines.count] {
		row := line
		suffix: f32
		if lines.truncated && i+1 == lines.count {
			suffix = fonts.measure(s.f, "…", lines.size, o.bold)
			if suffix > b.w { return }
			for len(row) > 0 && fonts.measure(s.f, row, lines.size, o.bold)+suffix > b.w {
				row = row[:previous(row, len(row))]
			}
		}
		width := fonts.measure(s.f, row, lines.size, o.bold)
		x := b.x
		if o.center { x += (b.w-width-suffix)/2 }
		fonts.draw(s.f, row, x, y, lines.size, ink, o.bold)
		if suffix > 0 { fonts.draw(s.f, "…", x+width, y, lines.size, ink, o.bold) }
		y += lines.step
	}
}

angled :: proc(s: layout.Surface, b: layout.Rect, value: string, size: int, degrees: f32, fill, ink, border: u32) {
	prev := s.r.rotation
	defer s.r.rotation = prev
	gles.rotate(s.r, b.x+b.w/2, b.y+b.h/2, degrees*math.PI/180)
	layout.panel(s, b, fill, border, theme.Card_Radius, 1)
	draw(s, layout.inset(b, 3), value, {size=size, max_lines=2, ink=ink, bold=true, center=true})
}
