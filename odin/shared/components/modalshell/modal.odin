package modalshell

import "../card"
import "../actionbutton"
import "../design"
import "../../ui/layout"
import "../../ui/text"

Regions :: struct { panel, title, close, body, footer: layout.Rect }

regions :: proc(width, height: f32, footer: f32 = 0, hide_close: bool = false) -> Regions {
	w, h := clamp(width, 200, 992), clamp(height, 200, 552)
	r: Regions
	r.panel = {(1024-w)/2,(600-h)/2,w,h}
	r.body = layout.inset(r.panel,24)
	r.title = design.take(&r.body,44,16)
	if !hide_close {
		r.title.w -= 52
		r.close = {r.title.x+r.title.w+8,r.title.y,44,44}
	}
	if footer > 0 {
		f := min(footer+16,r.body.h)
		r.footer = layout.inset({r.body.x,r.body.y+r.body.h-f,r.body.w,f},8)
		r.body.h = max(0,r.body.h-f-16)
	}
	return r
}

draw :: proc(s: layout.Surface, r: Regions, title: string) {
	design.panel(s,layout.screen(),0x00000066,0,0,0)
	card.draw(s,r.panel)
	text.draw(s,r.title,title,{size=24,minimum=16,bold=true,max_lines=1})
	if r.close.w > 0 { actionbutton.draw(s,r.close,"",{variant=.Outline, icon=.Close}) }
}

dismisses :: proc(r: Regions, x,y: f32) -> bool {
	return !layout.contains(r.panel,x,y) || layout.contains(r.close,x,y)
}
