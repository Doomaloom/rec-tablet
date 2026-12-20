package setup

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "../../app"
import "../../curriculum"
import "../../platform/sdl"
import "../../repository/store"
import nav "../../navigation"
import "filetransfer"
import "sessionsharing"

tap :: proc(v: ^app.View,x,y: f32) {
	app.handle(v,{kind=.Down,x=x,y=y},v.now+160)
	app.handle(v,{kind=.Up,x=x,y=y},v.now+20)
}

@(test)
settings_and_export :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	dir,e:=os.make_directory_temp("","setup",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	b: curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b)) { return }
	db,err:=store.open(fmt.aprintf("%s/db",dir),&b)
	if !testing.expect(t,err=="",err) { return }
	defer store.close(&db)
	n:=new(nav.Controller)
	if !testing.expect(t,nav.init(n,"")) { return }
	defer nav.destroy(n)
	c: Component
	init(&c,n,&db)
	saved:=false
	c.owner,c.initial_folder=&saved,dir
	c.server=proc(o: rawptr) -> string { return "https://example." }
	c.save_server=proc(o: rawptr,value: string) -> string {
		(^bool)(o)^=value=="https://example.invalid"
		return ""
	}
	if !testing.expect(t,nav.open_setup(n)=="" && n.state.screen=="maintenance") { return }
	v:=new(app.View)
	app.mount(v,nav.presenter(n),0,{select_row=nav.choose})
	defer app.close(v)
	tap(v,280,170)
	if !testing.expect(t,v.state.input!=nil) { return }
	event:=sdl.Event{kind=.Text}
	copy(event.bytes[:],transmute([]byte)string("invalid/"))
	app.handle(v,event,v.now+50)
	app.handle(v,{kind=.Enter},v.now+80)
	testing.expect(t,saved && n.state.compose_overlay==nil)
	path:=fmt.aprintf("%s/%s",dir,filetransfer.Default_Name)
	testing.expect(t,os.write_entire_file(path,transmute([]byte)string("existing"))==nil)
	for replace in ([2]bool{false,true}) {
		tap(v,300,90)
		if !testing.expect(t,v.state.compose_overlay!=nil,n.state.notice) { return }
		app.handle(v,{kind=.Enter},v.now+50)
		if !testing.expect(t,v.state.input!=nil) { return }
		app.handle(v,{kind=.Enter},v.now+50)
		testing.expect(t,v.state.compose_overlay!=nil && v.state.input==nil)
		if replace { app.handle(v,{kind=.Enter},v.now+50) } else { app.handle(v,{kind=.Back},v.now+50) }
		data,read_err:=os.read_entire_file(path,context.allocator)
		testing.expect(t,read_err==nil && v.state.compose_overlay==nil && !v.state.error,v.state.notice)
		if replace { testing.expect(t,strings.contains(string(data),"rec-tablet-results")) }
		else { testing.expect(t,string(data)=="existing") }
	}
}

@(test)
local_names_and_urls :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	for name in ([]string{"",".","..","../results","/tmp/results","a\\b"}) {
		_,err:=filetransfer.destination("/tmp",name)
		testing.expect(t,err!="")
	}
	path,err:=filetransfer.destination("/tmp"," results.txt ")
	testing.expect(t,err=="" && path=="/tmp/results.json",path)
	picker:=filetransfer.Picker{folder="/a/b"}
	testing.expect(t,filetransfer.parent(&picker)=="/a")
	for value in ([]string{"http://example.com","https://user@example.com","https://example.com?x"}) {
		testing.expect(t,sessionsharing.save(value,nil,proc(o: rawptr,v: string) -> string { return "" })!="")
	}
}
