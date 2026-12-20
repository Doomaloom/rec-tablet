package theme

Width :: 1024
Height :: 600
Display_Label :: "10.1-inch · 1024×600"
Blue :: 0x007accff
Navy :: 0x005f99ff
White :: 0xffffffff
Background :: 0xe6f7ffff
Muted :: 0x005f99b3
Red :: 0xd64545ff
Amber :: 0xc45300ff
Green :: 0x17675dff
Text :: 0x333333ff
Hover :: 0x66d9efff
Control_Radius :: 16
Card_Radius :: 24
Target :: 44

alpha :: proc(color: u32, a: u8) -> u32 { return color & 0xffffff00 | u32(a) }

opacity :: proc(color: u32, a: u8) -> u32 {
	return alpha(color, u8((color & 255) * u32(a) / 255))
}
