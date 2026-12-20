package feature_assessment

import "core:fmt"
import "../../shared/ui/layout"
import "../../shared/ui/theme"
import "../../shared/ui/button"
import "../../shared/ui/text"

heat_track :: proc(s:layout.Surface,b:layout.Rect,n,total:int,ink:u32,remaining:u32=theme.Line) {
	if total <= 16 {
		for i in 0..<total {
			layout.panel(s,layout.cell(b,i,total,1,3),i<n ? ink : remaining,0,2,0)
		}
	} else {
		layout.panel(s,b,remaining,0,2,0)
		if n>0 { layout.panel(s,{b.x,b.y,b.w*f32(n)/f32(total),b.h},ink,0,2,0) }
	}
}

draw_timed :: proc(v:^View,s:layout.Surface,item:^Control)->bool {
	b,h := item.box,&v.c.heat
	down := item==v.pressed
	buf:[64]byte
	#partial switch item.action {
	case .None:
		if item!=v.heat_summary { return false }
		layout.panel(s,b,theme.Action_Hover,0,4,0)
		text.draw(s,{b.x+14,b.y,170,b.h},fmt.bprintf(buf[:],"%d selected",len(h.selection)),{size=17,bold=true,ink=theme.Wash})
		text.draw(s,{b.x+b.w-216,b.y,138,b.h},"Laps needed",{size=18,bold=true,ink=theme.Surface})
		value := "–"
		if h.digits>0 { value=fmt.bprintf(buf[:],"%0*d",h.digits,h.laps) }
		text.draw(s,{b.x+b.w-84,b.y,78,b.h},value,{size=30,bold=true,center=true,ink=theme.Surface})
	case .Reset:
		button.draw(s,b,item.label,{fill=theme.Surface,ink=theme.Muted,outlined=true,outline_ink=theme.Line,size=21,pressed=down})
	case .Toggle:
		status := v.heat_phase==.Running ? "RUNNING" : v.heat_phase==.Paused ? "PAUSED" : "READY"
		fill:u32 = v.heat_phase==.Running ? theme.Action_Hover : theme.Accent
		layout.panel(s,b,down ? theme.Rail_Hover : fill,0,4,0)
		layout.panel(s,{b.x+18,b.y+27,10,10},v.heat_phase==.Running ? theme.Surface : theme.Rail_Focus,0,5,0)
		text.draw(s,{b.x+38,b.y,120,b.h},status,{size=15,bold=true,ink=theme.Surface})
		text.draw(s,b,item.label,{size=27,bold=true,center=true,ink=theme.Surface})
	case .Select:
		r:=item.row
		if !v.live {
			fill,ink:u32 = theme.Surface,theme.Ink
			if r.selected { fill,ink=theme.Accent,theme.Surface }
			if down { fill = r.selected ? theme.Action_Hover : theme.Wash }
			layout.panel(s,b,fill,r.selected ? fill : theme.Line,6,1)
			check:=layout.Rect{b.x+10,b.y+(b.h-26)/2-3,24,24}
			if r.selected { button.icon(s,check,.Check,ink) }
			else { layout.panel(s,layout.inset(check,3),fill,theme.Border,4,1) }
			text.draw(s,{b.x+39,b.y+2,b.w-46,b.h-12},item.label,{size=18,minimum=12,max_lines=2,bold=true,ink=ink})
			if r.progress_segments>0 { heat_track(s,{b.x+11,b.y+b.h-9,b.w-22,4},r.progress_segments,3,r.selected ? theme.Surface : theme.Success,r.selected ? theme.opacity(theme.Surface,60) : theme.Line) }
			return true
		}
		p:=v.heat_rows[item.value]
		done:=r.progress_value>=r.progress_total
		ink:u32=theme.Accent
		if done { ink=r.selected ? theme.Success : theme.Warning }
		layout.panel(s,b,down ? theme.Wash : theme.Surface,theme.Line,6,1)
		name:=layout.Rect{b.x+13,b.y+2,b.w-129,b.h-14}
		if done {
			name.w-=80
			side:=layout.Rect{b.x+b.w-115,b.y+5,110,b.h-10}
			layout.panel(s,side,ink,0,4,0)
			text.draw(s,{side.x,side.y,side.w,side.h*0.43},r.selected ? "ON TIME" : "LATE",{size=13,bold=true,ink=theme.Surface,center=true})
			text.draw(s,{side.x+3,side.y+side.h*0.38,side.w-6,side.h*0.59},format_time(buf[:],u64(p.elapsed_ms)),{size=23,minimum=12,bold=true,ink=theme.Surface,center=true})
		}
		text.draw(s,name,p.name,{size=20,minimum=14,max_lines=2,bold=true,ink=theme.Ink})
		text.draw(s,{name.x+name.w,name.y,done ? 80 : 108,name.h},fmt.bprintf(buf[:],"%d/%d",r.progress_value,r.progress_total),{size=done ? 18 : 26,minimum=14,bold=true,center=true,ink=ink})
		heat_track(s,{b.x+13,b.y+b.h-11,b.w-(done ? 139 : 26),5},r.progress_value,r.progress_total,ink)
	case: return false
	}
	return true
}
