package setup

import "core:mem/virtual"
import nav "../../navigation"
import "../../platform/sdl"
import "../../shared/components/field"
import "../../shared/components/textinput"
import "../../shared/ui/layout"
import "../../shared/ui/text"
import "../../shared/ui/theme"
import "filetransfer"
import "internal/dialogs"

compose :: proc(owner: rawptr,s: layout.Surface) {
	v := (^View)(owner)
	body:=dialogs.draw(s,v.mode,v.pressed)
	#partial switch v.mode {
	case .Folder: filetransfer.draw(&v.picker,s,body,v.pressed-3)
	case .Filename,.Server:
		b:=field.draw(s,body,{label=v.mode==.Server ? "Server URL" : "File name",helper=v.mode==.Server ? "Enter the address of your sharing server." : "The export will be saved as a JSON file.",error=v.prompt})
		b.h=52
		textinput.draw(s,b,&v.input)
	case .Replace: text.draw(s,body,v.prompt,{size=18,minimum=14,max_lines=4,ink=theme.Danger,bold=true})
	}
}

hit :: proc(v: ^View,x,y: f32) -> int {
	r:=dialogs.regions(v.mode)
	if v.mode==.Folder {
		for i in 0..<filetransfer.Page_Size+3 {
			if filetransfer.enabled(&v.picker,i) && layout.contains(filetransfer.bounds(r.body,i),x,y) { return i+3 }
		}
	}
	return dialogs.hit(r,x,y)
}

activate :: proc(v: ^View,id: int) {
	c:=v.c
	context.allocator=virtual.arena_allocator(&c.n.screens[c.n.current])
	switch id {
	case dialogs.Cancel: nav.refresh(c.n)
	case dialogs.Accept: accept(v)
	case 4: v.picker.page-=1
	case 5: v.picker.page+=1
	case:
		c.next=.Folder
		c.folder=id==3 ? filetransfer.parent(&v.picker) : filetransfer.child(&v.picker,id-6)
		if err:=nav.refresh(c.n); err!="" {
			c.n.state.compose_overlay,c.n.state.handle_body=nil,nil
			nav.changed(c.n)
		}
	}
}

handle :: proc(owner: rawptr,e: sdl.Event,now: u64) -> bool {
	v := (^View)(owner)
	n:=v.c.n
	if n.closed || n.state.owner!=v || n.state.compose_overlay==nil { return false }
	#partial switch e.kind {
	case .Down: v.pressed=hit(v,e.x,e.y)
	case .Move: if v.pressed!=hit(v,e.x,e.y) { v.pressed=0 }
	case .Up:
		id:=v.pressed
		v.pressed=0
		if id!=0 && id==hit(v,e.x,e.y) { activate(v,id) }
	case .Back: activate(v,dialogs.Cancel)
	case .Enter: activate(v,dialogs.Accept)
	case .Text,.Edit:
		if n.state.input!=nil {
			v.prompt=""
			if e.kind==.Edit { textinput.edit(&v.input,textinput.Key(e.key)) } else {
				event:=e
				if !textinput.insert(&v.input,sdl.input(&event)) { v.prompt="Invalid text or input too long." }
			}
		}
	}
	return true
}
