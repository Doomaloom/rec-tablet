package host

import "core:fmt"
import "core:os"
import "core:testing"
import "core:time"
import "../../curriculum"
import "../../features/login"
import nav "../../navigation"
import "../../platform/memory"
import "../../transfer"
import "../session"

fetch_fixture :: proc(server,code: string,cancel: ^bool) -> (transfer.ClassPackage,string) {
	if code!="123456" || server!="https://test.invalid" { return {},"Sign-in failed" }
	raw := `{"package":{"schemaVersion":1,"kind":"rec-tablet-classes","datasetId":"d","instructor":"Teacher",
		"courses":[{"sourceId":"c","name":"Course","level":"splash 1","startTime":"10:00","lessonDates":["2026-01-02"],
		"swimmers":[{"sourceId":"p","name":"Example"}]}]}}`
	return transfer.decode_shared_package(transmute([]byte)raw,server)
}

finish :: proc(t: ^testing.T,h: ^Host) {
	for i in 0..<5000 {
		memory.reset_frame(&h.mem)
		if err:=tick(h,u64(i+200)); !testing.expect(t,err=="",err) { return }
		if !session.busy(&h.device) && !h.logout_requested && (!h.w.active || !nav.busy(&h.w.n)) { return }
		time.sleep(time.Millisecond)
	}
	testing.expect(t,false,"Session timed out")
}

@(test)
mount_and_logout :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	dir,e:=os.make_directory_temp("","host",context.allocator)
	if !testing.expect(t,e==nil) { return }
	defer os.remove_all(dir)
	h:=new(Host)
	if !testing.expect(t,memory.init(&h.mem)) { return }
	defer memory.destroy(&h.mem)
	b: curriculum.Bundle
	if !testing.expect(t,curriculum.init(&b,h.mem.session)) { return }
	db:=fmt.aprintf("%s/base",dir)
	if err:=session.init(&h.device,db,"",&b); !testing.expect(t,err=="",err) { return }
	defer session.close(&h.device)
	h.device.fetch=fetch_fixture
	context.allocator,context.temp_allocator=h.mem.frame,h.mem.frame
	mount_login(h)
	defer login.deactivate(&h.form)
	defer unmount(h)
	h.dirty=false
	testing.expect(t,wait_time(h,0)==-1)
	h.form.pressed=.Clear
	testing.expect(t,wait_time(h,10)==login.Hold_MS-10)
	login.tick(&h.form,login.Hold_MS)
	testing.expect(t,h.form.settings)
	login.back(&h.form)
	testing.expect(t,save_server(h,"https://test.invalid/")=="")
	for _ in 0..<6 { login.digit(&h.form,"0") }
	login.submit(&h.form)
	h.dirty=false
	testing.expect(t,wait_time(h,0)==16)
	finish(t,h)
	testing.expect(t,h.form.error && !h.w.active)
	login.clear(&h.form)
	for digit in ([]string{"1","2","3","4","5","6"}) { login.digit(&h.form,digit) }
	login.submit(&h.form)
	finish(t,h)
	n:=&h.w.n
	if !testing.expect(t,h.w.active && n.state.screen=="classes" && len(n.state.rows)==1,h.device.err) { return }
	testing.expect(t,n.date=="2026-01-02" && h.w.setup.server(h.w.setup.owner)=="https://test.invalid")
	testing.expect(t,nav.select_row(n,n.state.rows[0].id)=="")
	memory.reset_frame(&h.mem)
	testing.expect(t,nav.select_row(n,"attendance")=="")
	if !testing.expect(t,len(n.state.rows)==1) { return }
	testing.expect(t,nav.select_row(n,n.state.rows[0].id)=="")
	request_logout(h)
	finish(t,h)
	testing.expect(t,!h.w.active && !h.form.closed && h.device.store==nil)
	login.digit(&h.form,"4")
	h.device.notice="Upload finished"
	login.inform(&h.form,h.device.notice)
	testing.expect(t,h.form.length==1 && h.form.code[0]=='4')
}
