package textinput

import "core:unicode/utf8"
import "../design"
import "../../ui/layout"
import "../../ui/theme"
import "../../../platform/gles"
import "../../../platform/fonts"

// Owned single-line buffer. Selection and focus live with the feature.
Input :: struct {
	data: [2048]u8,
	length, cursor: int,
	focused, disabled, accent: bool,
}

value :: proc(i: ^Input) -> string { return string(i.data[:i.length]) }

insert :: proc(i: ^Input, chunk: string) -> bool {
	if i.disabled || i.length+len(chunk)>len(i.data) || !utf8.valid_string(chunk) { return false }
	for ch in chunk { if ch < 32 || ch == 127 { return false } }
	copy(i.data[i.cursor+len(chunk):], i.data[i.cursor:i.length])
	copy(i.data[i.cursor:], transmute([]u8)chunk)
	i.length += len(chunk)
	i.cursor += len(chunk)
	return true
}

Key :: enum { Left, Right, Home, End, Backspace, Delete }
edit :: proc(i: ^Input, key: Key) {
	if i.disabled { return }
	_, prev := utf8.decode_last_rune(i.data[:i.cursor])
	_, next := utf8.decode_rune(i.data[i.cursor:i.length])
	switch key {
	case .Left: i.cursor -= prev
	case .Right: i.cursor += next
	case .Home: i.cursor = 0
	case .End: i.cursor = i.length
	case .Backspace:
		copy(i.data[i.cursor-prev:], i.data[i.cursor:i.length])
		i.length -= prev
		i.cursor -= prev
	case .Delete:
		copy(i.data[i.cursor:], i.data[i.cursor+next:i.length])
		i.length -= next
	}
}

draw :: proc(s: layout.Surface, b: layout.Rect, i: ^Input, placeholder: string = "") {
	active := i.focused && !i.disabled
	design.panel(s, b, i.accent ? theme.Surface : theme.Background,
		active ? theme.Focus : theme.Border, theme.Control_Radius, active ? 3 : 1)
	v := value(i)
	ink: u32 = theme.Ink
	if i.disabled || v == "" { ink = theme.Muted }
	prefix := fonts.measure(s.f, v[:i.cursor], 14)
	if v == "" { v = placeholder }
	x := b.x+10-max(0, prefix-b.w+22)
	y := b.y+(b.h-17)/2
	gles.clip(s.r, b.x+8, b.y, b.w-16, b.h)
	fonts.draw(s.f, v, x, y, 14, ink)
	if active { gles.rect(s.r, x+prefix, y, 2, 17, 0, theme.Focus) }
	gles.unclip(s.r)
}
