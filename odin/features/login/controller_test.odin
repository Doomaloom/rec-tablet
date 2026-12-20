package login

import "core:testing"
import "../../shared/ui/layout"
import "../../shared/components/textinput"

Recorder :: struct { calls, cancellations: int, code: [6]u8 }
record :: proc(data: rawptr, code: [6]u8, id: u64) {
	r := cast(^Recorder)data
	r.calls += 1
	r.code = code
}
cancel :: proc(data: rawptr) { (cast(^Recorder)data).cancellations += 1 }

@(test)
lifecycle :: proc(t: ^testing.T) {
	r: Recorder
	c := Component{options={data=&r,login=record,cancel=cancel}}
	p := presenter(&c)
	digit(&c,"12")
	digit(&c,"x")
	p.submit(p.owner)
	testing.expect(t,c.length == 0 && r.calls == 0)
	for _ in 0..<7 { digit(&c,"0") }
	submit(&c)
	clear(&c)
	erase(&c)
	open_setup(&c)
	submit(&c)
	testing.expect(t,r.calls == 1 && c.busy && c.length == 6 && !c.settings && string(r.code[:]) == "000000")
	complete(&c,1,"Try again")
	testing.expect(t,!c.busy && snapshot(&c).error && snapshot(&c).notice == "Try again")
	erase(&c)
	testing.expect(t,!c.error && c.length == 5)
	digit(&c,"1")
	submit(&c)
	complete(&c,1,"Stale")
	testing.expect(t,c.busy && !c.error)
	deactivate(&c)
	deactivate(&c)
	complete(&c,2,"Too late")
	testing.expect(t,r.cancellations == 1 && c.closed && c.length == 0 && !c.error)
}

@(test)
setup :: proc(t: ^testing.T) {
	c: Component
	inform(&c,"Results uploaded")
	testing.expect(t,snapshot(&c).notice == "Results uploaded" && !snapshot(&c).error)
	digit(&c,"2")
	handle(&c,{kind=.Down,x=320,y=400},0)
	handle(&c,{kind=.Move,x=0,y=0},50)
	tick(&c,3000)
	testing.expect(t,!c.settings && c.length == 1)
	handle(&c,{kind=.Down,x=320,y=400},4000)
	tick(&c,6999)
	testing.expect(t,!c.settings)
	tick(&c,7000)
	handle(&c,{kind=.Up,x=320,y=400},7010)
	testing.expect(t,snapshot(&c).screen == "login_setup" && c.length == 1)
	activate(&c,.Server)
	handle(&c,{kind=.Text,bytes={0='a',1='b'}},7100)
	handle(&c,{kind=.Edit,key=.Backspace},7200)
	testing.expect(t,c.modal && textinput.value(&c.server) == "a")
	back(&c)
	testing.expect(t,!c.modal && c.settings)
	home(&c)
	testing.expect(t,snapshot(&c).screen == "login")
}

@(test)
setup_lifetime :: proc(t: ^testing.T) {
	r: Recorder
	c := Component{options={data=&r,cancel=cancel}}
	p := presenter(&c)
	digit(&c,"7")
	testing.expect(t,snapshot(&c).on_leave == nil)
	open_setup(&c)
	testing.expect(t,snapshot(&c).on_leave == nil)
	handle(&c,{kind=.Edit,key=.Backspace},0)
	testing.expect(t,c.length == 1 && c.code[0] == '7')
	testing.expect(t,bounds(.Back) == layout.Rect{4,4,52,294})
	testing.expect(t,bounds(.Home) == layout.Rect{4,302,52,294})
	m := modal_regions()
	testing.expect(t,m.panel.w == 600 && m.footer.x == m.body.x+8)
	testing.expect(t,m.footer.y+m.footer.h == m.panel.y+m.panel.h-32)
	activate(&c,hit(&c,24,400))
	testing.expect(t,!c.settings && !c.closed && r.cancellations == 0)
	p.deactivate(p.owner)
	testing.expect(t,c.closed && r.cancellations == 1)
}

count_refresh :: proc(data: rawptr) { (cast(^int)data)^ += 1 }

@(test)
hold_and_enter :: proc(t: ^testing.T) {
	r: Recorder
	c := Component{options={data=&r,login=record}}
	for _ in 0..<6 { digit(&c,"1") }
	redraws: int
	subscribe(&c,count_refresh,&redraws)
	handle(&c,{kind=.Down,x=320,y=400},10)
	handle(&c,{kind=.Move,x=321,y=402},20)
	testing.expect(t,redraws == 1 && c.pressed == .Clear)
	handle(&c,{kind=.Enter},30)
	testing.expect(t,c.pressed == .None && c.busy && r.calls == 1)
	complete(&c,1,"Failed")
	tick(&c,4000)
	testing.expect(t,!c.settings && c.length == 6)
}
