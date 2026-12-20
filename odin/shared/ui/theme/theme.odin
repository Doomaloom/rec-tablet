package theme

Width :: 1024
Height :: 600
Display_Label :: "10.1-inch · 1024×600"

// Pool blue, in RGBA order.
Rail :: 0x00558cff
Rail_Item :: 0x00629eff
Rail_Hover :: 0x00426cff
Rail_Text :: 0xffffffff
Rail_Focus :: 0xffda69ff
Selected :: 0xffffffff
Selected_Text :: 0x004671ff
Background :: 0xe6f7ffff
Wash :: 0xd8f2ffff
Surface :: 0xffffffff
Ink :: 0x102f46ff
Muted :: 0x39586cff
Accent :: 0x00649fff
Action_Hover :: 0x00365aff
On_Action :: 0xffffffff
Line :: 0xadcfdfff
Border :: 0x577991ff
Focus :: 0x06264eff
Success :: 0x126342ff
Danger :: 0xad232eff
Danger_Hover :: 0x871a22ff
Warning :: 0x954000ff

Blue :: Accent
Navy :: Rail
White :: Surface
Green :: Success
Red :: Danger
Amber :: Warning
Text :: Ink
Hover :: Wash

Control_Radius :: 4
Card_Radius :: 6
Body_Size :: 16
Target :: 44

alpha :: proc(color: u32, a: u8) -> u32 { return color & 0xffffff00 | u32(a) }

opacity :: proc(color: u32, a: u8) -> u32 {
	return alpha(color, u8((color & 255) * u32(a) / 255))
}
