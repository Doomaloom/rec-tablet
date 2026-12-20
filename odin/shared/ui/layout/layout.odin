package layout

import "../theme"
import "../../../platform/gles"
import "../../../platform/fonts"

Outer_Margin :: 4
Gap :: 4
Rail_Width :: 52
Content_Inset :: Outer_Margin + Rail_Width + Gap
Header_Height :: 44
Button_Padding :: 8

Rect :: struct { x, y, w, h: f32 }
Surface :: struct { r: ^gles.Renderer, f: ^fonts.Cache }

screen :: proc() -> Rect { return {0, 0, theme.Width, theme.Height} }

contains :: proc(b: Rect, x, y: f32) -> bool {
	return x >= b.x && y >= b.y && x < b.x+b.w && y < b.y+b.h
}

inset :: proc(b: Rect, pad: f32) -> Rect {
	return {b.x+pad, b.y+pad, max(0, b.w-2*pad), max(0, b.h-2*pad)}
}

cell :: proc(b: Rect, index, columns, rows: int, gap: f32 = Gap) -> Rect {
	if index < 0 || columns <= 0 || rows <= 0 || index/columns >= rows { return {} }
	dx := (b.w+gap)/f32(columns)
	dy := (b.h+gap)/f32(rows)
	return {b.x+f32(index%columns)*dx, b.y+f32(index/columns)*dy, max(0, dx-gap), max(0, dy-gap)}
}

panel :: proc(s: Surface, b: Rect, fill, stroke: u32, radius, border: f32) {
	inner := b
	if border > 0 {
		gles.rect(s.r, b.x, b.y, b.w, b.h, radius, stroke, (fill & 255) < 255 ? border : 0)
		inner = inset(b, border)
	}
	gles.rect(s.r, inner.x, inner.y, inner.w, inner.h, max(0, radius-border), fill)
}
