package fonts

import "../gles"
import "core:math"

regular :: #load("../../../src/shared/components/design/fonts/Rubik-Regular.ttf")
semibold :: #load("../../../src/shared/components/design/fonts/Rubik-SemiBold.ttf")

Glyph :: struct {
	key: u64,
	u, v, w, h, left, top: f32,
}

CHECK :: 0xffffffff
Item :: struct { index: u32, x, y: f32 }
Run :: struct {
	stamp: u64,
	text: [256]u8,
	items: [256]Item,
	size, length, count: int,
	bold: bool,
	width: f32,
}

// One cache per renderer. Layouts reference glyph indices so recycling the
// atlas never invalidates shaped text. No caller string survives the call.
Cache :: struct {
	r: ^gles.Renderer,
	lib, buf: rawptr,
	faces: [2]^Face,
	fonts: [2]rawptr,
	sizes: [2]int,
	glyphs: [4096]Glyph,
	runs: [256]Run,
	stamp: u64,
	x, y, row_height, used: int,
	tile: [256*256]u8,
	shapes, uploads: int,
}

init :: proc(c: ^Cache, r: ^gles.Renderer) -> (err: string) {
	c.r = r
	defer if err != "" { destroy(c) }
	if FT_Init_FreeType(&c.lib) != 0 { return "FreeType init failed" }
	for i in 0..<2 {
		bytes := regular
		if i == 1 { bytes = semibold }
		if FT_New_Memory_Face(c.lib, raw_data(bytes), len(bytes), 0, &c.faces[i]) != 0 {
			return "Rubik face unavailable"
		}
		c.fonts[i] = hb_ft_font_create_referenced(c.faces[i])
		if c.fonts[i] == nil { return "Rubik shaping font unavailable" }
	}
	c.buf = hb_buffer_create()
	if c.buf == nil || hb_buffer_allocation_successful(c.buf) == 0 { return "HarfBuzz buffer unavailable" }
	return ""
}

destroy :: proc(c: ^Cache) {
	if c.buf != nil { hb_buffer_destroy(c.buf) }
	for i in 0..<2 {
		if c.fonts[i] != nil { hb_font_destroy(c.fonts[i]) }
		if c.faces[i] != nil { FT_Done_Face(c.faces[i]) }
	}
	if c.lib != nil { FT_Done_FreeType(c.lib) }
	c^ = {}
}

set_size :: proc(c: ^Cache, face, size: int) -> bool {
	if size < 1 || size > 128 {
		c.r.err = "Rubik size outside 1..128 pixels"
		return false
	}
	if c.sizes[face] == size { return true }
	if FT_Set_Pixel_Sizes(c.faces[face], 0, u32(size)) != 0 {
		c.r.err = "Rubik pixel size failed"
		return false
	}
	hb_ft_font_changed(c.fonts[face])
	c.sizes[face] = size
	return true
}

lookup :: proc(c: ^Cache, face, size: int, index: u32) -> ^Glyph {
	key := u64(face)<<48 | u64(size)<<32 | u64(index)
	hash := (key*11400714819323198485)>>52
	slot := &c.glyphs[hash]
	for slot.key != 0 {
		if slot.key == key { return slot }
		hash = (hash+1)%len(c.glyphs)
		slot = &c.glyphs[hash]
	}
	if FT_Load_Glyph(c.faces[face], index, 4) != 0 {
		c.r.err = "Rubik glyph rasterization failed"
		return nil
	}
	g := c.faces[face].slot
	b := g.bitmap
	// Transparent gutter around each glyph prevents linear filtering bleed.
	w, h := int(b.width)+2, int(b.rows)+2
	if w*h > len(c.tile) || w > gles.ATLAS || h > gles.ATLAS || b.pitch < 0 || b.mode != 2 {
		c.r.err = "Unsupported Rubik bitmap"
		return nil
	}
	if c.x+w > gles.ATLAS {
		c.x, c.y, c.row_height = 0, c.y+c.row_height, 0
	}
	if c.y+h > gles.ATLAS || c.used >= len(c.glyphs)*3/4 {
		gles.flush(c.r)
		c.glyphs = {}
		c.x, c.y, c.row_height, c.used = 0, 0, 0, 0
		return lookup(c, face, size, index)
	}
	for i in 0..<w*h { c.tile[i] = 0 }
	for j in 0..<h-2 {
		start := (j+1)*w+1
		src := j*int(b.pitch)
		copy(c.tile[start:start+w-2], b.buffer[src:src+w-2])
	}
	gles.upload(c.x, c.y, w, h, &c.tile)
	slot^ = {key, f32(c.x+1), f32(c.y+1), f32(b.width), f32(b.rows), f32(g.left), f32(g.top)}
	c.x += w
	c.row_height = max(c.row_height, h)
	c.used += 1
	c.uploads += 1
	return slot
}

paint :: proc(c: ^Cache, face, size: int, item: Item, x, y: f32, color: u32) {
	if item.index == CHECK {
		// Rubik lacks U+2713. Render a vector mark with one em advance.
		em := f32(size)
		l, t := x+item.x, y+item.y-em*0.8
		gles.line(c.r,l+0.15*em,t+0.46*em,l+0.38*em,t+0.68*em,em*0.12,color)
		gles.line(c.r,l+0.38*em,t+0.68*em,l+0.85*em,t+0.15*em,em*0.12,color)
		return
	}
	g := lookup(c, face, size, item.index)
	if g == nil || g.w == 0 || g.h == 0 { return }
	gles.glyph(c.r, math.round(x+item.x)+g.left, math.round(y+item.y)-g.top, g.w, g.h, g.u, g.v, color)
}

layout :: proc(c: ^Cache, text: string, size: int, bold, render: bool, x, y: f32, color: u32) -> f32 {
	face := int(bold)
	if len(text) == 0 || !set_size(c, face, size) { return 0 }
	hash := u32(size*2+face)
	for byte in transmute([]u8)text { hash = (hash~u32(byte))*16777619 }
	// Keep exact matches in a bounded neighborhood. Evict its oldest
	// entry only after probing for a hit, so colliding labels coexist.
	c.stamp += 1
	start_slot := int(hash%len(c.runs))
	run := &c.runs[start_slot]
	for offset in 0..<16 {
		slot := &c.runs[(start_slot+offset)%len(c.runs)]
		if slot.stamp == 0 { run = slot; break }
		if slot.size == size && slot.bold == bold && slot.length == len(text) &&
		   string(slot.text[:slot.length]) == text {
			slot.stamp = c.stamp
			if render {
				for item in slot.items[:slot.count] { paint(c, face, size, item, x, y, color) }
			}
			return slot.width
		}
		if slot.stamp < run.stamp { run = slot }
	}
	c.shapes += 1
	hb_buffer_reset(c.buf)
	hb_buffer_add_utf8(c.buf, cstring(raw_data(text)), i32(len(text)), 0, i32(len(text)))
	hb_buffer_guess_segment_properties(c.buf)
	hb_shape(c.fonts[face], c.buf, nil, 0)
	n: u32
	info := hb_buffer_get_glyph_infos(c.buf, &n)
	pos := hb_buffer_get_glyph_positions(c.buf, &n)
	if info == nil || pos == nil || hb_buffer_allocation_successful(c.buf) == 0 {
		c.r.err = "Rubik shaping failed"
		return 0
	}
	cache := len(text) <= len(run.text) && int(n) <= len(run.items)
	baseline := f32(size)*f32(c.faces[face].ascender)/f32(c.faces[face].units)
	width: f32
	for i in 0..<n {
		item := Item{info[i].codepoint, width+f32(pos[i].x)/64, baseline-f32(pos[i].y)/64}
		advance := f32(pos[i].dx)/64
		start := int(info[i].cluster)
		if item.index == 0 && start+3 <= len(text) && text[start:start+3] == "✓" {
			item.index = CHECK
			advance = f32(size)
		}
		if cache { run.items[i] = item }
		if render { paint(c, face, size, item, x, y, color) }
		width += advance
	}
	if cache {
		run.stamp = c.stamp
		copy(run.text[:], transmute([]u8)text)
		run.length, run.size, run.bold, run.count, run.width = len(text), size, bold, int(n), width
	}
	return width
}

measure :: proc(c: ^Cache, text: string, size: int, bold: bool = false) -> f32 {
	return layout(c, text, size, bold, false, 0, 0, 0)
}

draw :: proc(c: ^Cache, text: string, x, y: f32, size: int, color: u32, bold: bool = false) {
	layout(c, text, size, bold, true, x, y, color)
}
