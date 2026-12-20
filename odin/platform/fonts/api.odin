package fonts


foreign import ft "system:freetype"
foreign ft {
	FT_Init_FreeType :: proc(lib: ^rawptr) -> i32 ---
	FT_New_Memory_Face :: proc(lib: rawptr, bytes: rawptr, size, index: int, face: ^^Face) -> i32 ---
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

foreign hb {
	hb_buffer_reset :: proc(buf: rawptr) ---
	hb_buffer_allocation_successful :: proc(buf:rawptr) -> i32 ---
	hb_ft_font_changed :: proc(font:rawptr) ---
	hb_buffer_get_glyph_positions :: proc(buf:rawptr, count:^u32) -> [^]Position ---
}
Position :: struct { dx, dy, x, y, private_data: i32 }

// Public FreeType 2 struct prefixes. Linux C long and Odin int are pointer-sized.
Face :: struct {
	header: [5]int,
	family, style: rawptr,
	strikes: i32,
	sizes: rawptr,
	maps: i32,
	charmaps: rawptr,
	generic: [2]rawptr,
	bbox: [4]int,
	units: u16,
	ascender: i16,
	metrics: [6]i16,
	slot: ^Slot,
}
Slot :: struct {
	library, face, next: rawptr,
	index: u32,
	generic: [2]rawptr,
	metrics: [8]int,
	linear, advance: [2]int,
	format: u32,
	bitmap: struct {
		rows, width: u32,
		pitch: i32,
		buffer: [^]u8,
		grays: u16,
		mode, palette_mode: u8,
		palette: rawptr,
	},
	left, top: i32,
}
