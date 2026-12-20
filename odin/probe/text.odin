package main

import "core:fmt"

foreign import ft "system:freetype"
foreign ft {
	FT_Init_FreeType :: proc(lib: ^rawptr) -> i32 ---
	FT_New_Memory_Face :: proc(lib: rawptr, bytes: rawptr, size, index: int, face: ^rawptr) -> i32 ---
	FT_Set_Pixel_Sizes :: proc(face: rawptr, width, height: u32) -> i32 ---
	FT_Load_Glyph :: proc(face: rawptr, index: u32, flags: i32) -> i32 ---
	FT_Done_Face :: proc(face: rawptr) -> i32 ---
	FT_Done_FreeType :: proc(lib: rawptr) -> i32 ---
}
Glyph_Info :: struct {
	codepoint, mask, cluster, var1, var2: u32,
}
foreign import hb "system:harfbuzz"
foreign hb {
	hb_ft_font_create_referenced :: proc(face: rawptr) -> rawptr ---
	hb_font_destroy :: proc(font: rawptr) ---
	hb_buffer_create :: proc() -> rawptr ---
	hb_buffer_destroy :: proc(buf: rawptr) ---
	hb_buffer_add_utf8 :: proc(buf: rawptr, text: cstring, size: i32, offset: u32, length: i32) ---
	hb_buffer_guess_segment_properties :: proc(buf: rawptr) ---
	hb_shape :: proc(font, buf, features: rawptr, count: u32) ---
	hb_buffer_get_glyph_infos :: proc(buf: rawptr, count: ^u32) -> [^]Glyph_Info ---
}

check_text :: proc() -> bool {
	rubik :: #load("../../src/shared/components/design/fonts/Rubik-Regular.ttf")
	lib, face: rawptr
	if FT_Init_FreeType(&lib) != 0 { return false }
	defer FT_Done_FreeType(lib)
	if FT_New_Memory_Face(lib, raw_data(rubik), len(rubik), 0, &face) != 0 { return false }
	defer FT_Done_Face(face)
	if FT_Set_Pixel_Sizes(face, 0, 24) != 0 { return false }
	font := hb_ft_font_create_referenced(face)
	if font == nil { return false }
	defer hb_font_destroy(font)
	buf := hb_buffer_create()
	defer hb_buffer_destroy(buf)
	hb_buffer_add_utf8(buf, "Swimming · José", -1, 0, -1)
	hb_buffer_guess_segment_properties(buf)
	hb_shape(font, buf, nil, 0)
	count: u32
	infos := hb_buffer_get_glyph_infos(buf, &count)
	if infos == nil || count == 0 { return false }
	FT_LOAD_RENDER :: 4
	for i in 0..<count {
		index := infos[i].codepoint
		if index == 0 || FT_Load_Glyph(face, index, FT_LOAD_RENDER) != 0 { return false }
	}
	fmt.println("HarfBuzz + FreeType: Rubik glyphs rendered", count)
	return true
}
