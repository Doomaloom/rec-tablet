package header

import "../internal/geometry"
import "../../contracts"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import "../../shared/ui/text"

reserve :: proc(b: ^layout.Rect, width: f32) -> layout.Rect {
	slot := layout.Rect{b.x+b.w-width,b.y,width,b.h}
	b.w = max(0,b.w-width-layout.Gap)
	return slot
}

compose :: proc(p: ^geometry.Plan, s: ^contracts.State, host: contracts.Presenter) {
	if s.hide_header { return }
	b := geometry.heading(s)
	if n := len(s.header_switch); n > 0 {
		area := reserve(&b, f32(n)*96-4)
		for a,i in s.header_switch {
			geometry.add(p,{box=layout.cell(area,i,n,1),label=a.label,owner=s.owner,run=a.run,
			                style={size=18,minimum=12,selected=a.selected,fill=a.selected ? theme.Accent : theme.Surface,
			                       ink=a.selected ? theme.On_Action : theme.Accent,outlined=!a.selected,outline_ink=theme.Border}})
		}
	}
	if n := len(s.header_actions); n > 0 {
		area := reserve(&b, f32(n)*102-4)
		for a,i in s.header_actions {
			geometry.add(p,{box=layout.cell(area,i,n,1),label=a.label,owner=s.owner,run=a.run,
			                style={size=a.font_size > 0 ? a.font_size : 18,minimum=12,
			                       fill=a.fill == 0 ? theme.Surface : a.fill,ink=a.ink == 0 ? theme.Accent : a.ink,
		                       outlined=a.fill == 0,outline_ink=theme.Border}})
		}
	} else if s.header_action != "" {
		geometry.add(p,{box=reserve(&b,s.header_width > 0 ? s.header_width : 98),id="header",label=s.header_action,
		                owner=host.owner,run=host.header,style={size=18,minimum=12}})
	}
	title := geometry.Control{box=b,id="title",kind=.Title,label=s.title,owner=s.owner,hold=s.hold_title,
	                          style={fill=theme.Surface,ink=theme.Ink,size=s.header_title_font_size > 0 ? s.header_title_font_size : 25,
	                                 minimum=s.fit_header ? 10 : 16,max_lines=-1}}
	if h := s.split_header; h != nil {
		title.box,title.label,title.style.size = layout.cell(b,0,2,1),h.left,22
		geometry.add(p,title)
		title.box,title.label,title.hold,title.id = layout.cell(b,1,2,1),h.right,nil,""
	}
	geometry.add(p,title)
}

draw_title :: proc(surface: layout.Surface,item: geometry.Control, pressed: bool) {
	b := item.box
	if pressed { layout.panel(surface,b,theme.Wash,0,theme.Control_Radius,0) }
	layout.panel(surface,{b.x,b.y+b.h-1,b.w,1},theme.Line,0,0,0)
	text.draw(surface,item.box,item.label,{size=item.style.size,minimum=item.style.minimum,
	          max_lines=-1,bold=true,ink=item.style.ink})
}

draw :: proc(surface: layout.Surface, s: ^contracts.State) {
	if s.hide_header { return }
	h:=contracts.info_height(s)
	if h==0 { return }
	b:=geometry.heading(s)
	b.y,b.h=b.y+b.h+layout.Gap,h
	buf: [4096]byte
	text.draw(surface,b,contracts.info_label(s,buf[:]),{size=contracts.info_size(s),minimum=12,bold=true,ink=theme.Muted})
}
