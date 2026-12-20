package dialogs

import "../../../../shared/components/modalshell"
import "../../../../shared/components/actionbutton"
import "../../../../shared/ui/layout"

Mode :: enum { None, Folder, Filename, Replace, Server }
Cancel :: 1
Accept :: 2

regions :: proc(mode: Mode) -> modalshell.Regions {
	if mode==.Folder { return modalshell.regions(700,510,52) }
	return modalshell.regions(600,292,52)
}

hit :: proc(r: modalshell.Regions,x,y: f32) -> int {
	if modalshell.dismisses(r,x,y) { return Cancel }
	for i in 0..<2 {
		if layout.contains(layout.cell(r.footer,i,2,1,8),x,y) { return i+1 }
	}
	return 0
}

draw :: proc(s: layout.Surface,mode: Mode,pressed: int) -> layout.Rect {
	r:=regions(mode)
	title,label:="Export Data","Save"
	#partial switch mode {
	case .Folder: title,label="Choose export folder","Choose folder"
	case .Server: title="Share Server"
	case .Filename: title="Name the export"
	case .Replace: title,label="Replace export?","Replace"
	}
	modalshell.draw(s,r,title)
	actionbutton.draw(s,layout.cell(r.footer,0,2,1,8),"Cancel",{size=.Large,variant=.Outline,pressed=pressed==Cancel})
	actionbutton.draw(s,layout.cell(r.footer,1,2,1,8),label,{size=.Large,variant=mode==.Replace ? .Danger : .Primary,pressed=pressed==Accept})
	return r.body
}
