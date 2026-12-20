package filetransfer

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "../../../shared/ui/layout"
import "../../../shared/ui/button"
import "../../../shared/ui/text"
import "../../../shared/ui/theme"

Picker :: struct {
	folder: string,
	dirs: []string,
	page: int,
}
Page_Size :: 8
Default_Name :: "rec-tablet-results.json"

open :: proc(p: ^Picker,path: string) -> string {
	dir := path
	if dir=="" {
		dir,_=os.user_home_dir(context.allocator)
		if dir=="" { dir,_=os.get_working_directory(context.allocator) }
	}
	list,err:=os.read_all_directory_by_path(dir,context.allocator)
	if err!=nil { return fmt.aprintf("Could not open folder: %v",err) }
	dirs: [dynamic]string
	for item in list {
		if item.type==.Directory && item.name!="." && item.name!=".." { append(&dirs,item.name) }
	}
	slice.sort(dirs[:])
	p^={folder=strings.clone(dir),dirs=dirs[:]}
	return ""
}

destination :: proc(folder,value: string) -> (string,string) {
	name:=strings.trim_space(value)
	if folder=="" || name=="" || name=="." || name==".." || strings.contains_any(name,"/\\\x00") {
		return "","Enter a file name without directories."
	}
	ext:=os.ext(name)
	if !strings.equal_fold(ext,".json") { name=fmt.aprintf("%s.json",name[:len(name)-len(ext)]) }
	path,err:=os.join_path({folder,name},context.allocator)
	if err!=nil { return "","Cannot build export file name." }
	return path,""
}

parent :: proc(p: ^Picker) -> string {
	if p.folder=="/" { return "/" }
	dir:=strings.trim_right(os.dir(strings.trim_right(p.folder,"/")),"/")
	if dir=="" { return "/" }
	return dir
}

child :: proc(p: ^Picker,index: int) -> string {
	dir,_:=os.join_path({p.folder,p.dirs[p.page*Page_Size+index]},context.allocator)
	return dir
}

bounds :: proc(b: layout.Rect,index: int) -> layout.Rect {
	if index<3 { return layout.cell({b.x,b.y+42,b.w,44},index,3,1) }
	return layout.cell({b.x,b.y+92,b.w,b.h-92},index-3,2,4)
}

enabled :: proc(p: ^Picker,index: int) -> bool {
	switch index {
	case 0: return p.folder!="/"
	case 1: return p.page>0
	case 2: return (p.page+1)*Page_Size<len(p.dirs)
	}
	return p.page*Page_Size+index-3<len(p.dirs)
}

draw :: proc(p: ^Picker,s: layout.Surface,b: layout.Rect,pressed: int) {
	path := layout.Rect{b.x,b.y,b.w,40}
	layout.panel(s,path,theme.Wash,0,theme.Control_Radius,0)
	text.draw(s,{b.x+8,b.y,b.w-16,40},p.folder,{size=17,minimum=13,max_lines=2,ink=theme.Ink,bold=true})
	if len(p.dirs)==0 {
		text.draw(s,{b.x,b.y+92,b.w,b.h-92},"No subfolders",{size=18,ink=theme.Muted,center=true})
	}
	for label,i in ([3]string{"Parent folder","Previous","Next"}) {
		button.draw(s,bounds(b,i),label,{size=18,fill=theme.Surface,ink=theme.Accent,outlined=true,outline_ink=theme.Border,disabled=!enabled(p,i),pressed=pressed==i})
	}
	for i in 0..<Page_Size {
		if !enabled(p,i+3) { break }
		button.draw(s,bounds(b,i+3),p.dirs[p.page*Page_Size+i],{size=18,minimum=14,selectable=true,pressed=pressed==i+3})
	}
}
