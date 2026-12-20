package setup

import "core:fmt"
import "core:os"
import nav "../../navigation"
import "../../repository/store"
import transfer "../../repository/transfer"
import "../../shared/components/textinput"
import "filetransfer"
import "internal/dialogs"
import "sessionsharing"

Component :: struct {
	n: ^nav.Controller,
	db: ^store.Store,
	owner: rawptr,
	server: proc(rawptr) -> string,
	save_server: proc(rawptr,string) -> string,
	initial_folder: string,
	next: dialogs.Mode,
	folder: string,
}

View :: struct {
	c: ^Component,
	mode: dialogs.Mode,
	input: textinput.Input,
	picker: filetransfer.Picker,
	pressed: int,
	path,prompt: string,
}

init :: proc(c: ^Component,n: ^nav.Controller,db: ^store.Store) {
	c^={n=n,db=db}
	nav.register(n,{owner=c,build=build,select_row=select_row},.Maintenance)
}

build :: proc(owner: rawptr) -> (nav.State,string) {
	c := (^Component)(owner)
	s := nav.initial_state(c.n)
	s.title="Device Setup"
	rows:=make([]nav.Row,2)
	rows[0]={id="export",label="Export Data · Attendance, attempts, and drafts"}
	rows[1]={id="server",label="Configure Share Server"}
	nav.paginate(c.n,&s,rows)
	if c.next==.None { return s,"" }
	v:=new(View)
	v.c,v.mode=c,c.next
	defer { c.next,c.folder=.None,"" }
	s.owner,s.compose_overlay,s.handle_body=v,compose,handle
	if v.mode==.Folder {
		if err:=filetransfer.open(&v.picker,c.folder); err!="" { return {},err }
	} else if v.mode==.Server {
		v.input.focused=true
		if c.server!=nil && !textinput.insert(&v.input,c.server(c.owner)) { return {},"Invalid server URL." }
		s.input=&v.input
	}
	return s,""
}

select_row :: proc(owner: rawptr,id: string) -> string {
	c := (^Component)(owner)
	switch id {
	case "export": c.next,c.folder=.Folder,c.initial_folder
	case "server": c.next=.Server
	}
	return ""
}

save :: proc(owner: rawptr) -> string {
	v := (^View)(owner)
	c := v.c
	err: string
	if v.mode==.Server {
		err=sessionsharing.save(textinput.value(&v.input),c.owner,c.save_server)
	} else {
		err=transfer.export_file(c.db,v.path)
	}
	if err=="" { nav.saved(c.n) }
	return err
}

accept :: proc(v: ^View) {
	n:=v.c.n
	switch v.mode {
	case .None: return
	case .Folder:
		v.mode=.Filename
		v.input.focused=true
		textinput.insert(&v.input,filetransfer.Default_Name)
		n.state.input=&v.input
		nav.changed(n)
		return
	case .Filename:
		path,err:=filetransfer.destination(v.picker.folder,textinput.value(&v.input))
		if err!="" { v.prompt=err; return }
		v.path=path
		if os.exists(path) {
			v.mode=.Replace
			v.prompt=fmt.aprintf("Replace %s?",os.base(path))
			n.state.input=nil
			nav.changed(n)
			return
		}
	case .Replace,.Server:
	}
	// Close the overlay before dispatch so persistence errors are visible.
	n.state.compose_overlay,n.state.handle_body,n.state.input=nil,nil,nil
	nav.run(n,save,v)
}
