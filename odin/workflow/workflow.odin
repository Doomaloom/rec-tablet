// A workflow borrows the instructor store. Keep it stationary through destroy.
package workflow

import "core:strings"
import "../contracts"
import nav "../navigation"
import "../repository/store"
import classes "../features/classes"
import attendance "../features/attendance"
import assessment "../features/assessment"
import "../features/lessonplan"
import feedback "../features/feedback"
import "../features/setup"

Options :: struct {
	owner: rawptr,
	logout: contracts.Callback,
	server: proc(rawptr) -> string,
	save_server: proc(rawptr,string) -> string,
	sync_notice: string,
	async_saves: bool,
}

Workflow :: struct {
	n: nav.Controller,
	classes: classes.Component,
	attendance: attendance.Component,
	assessment: assessment.Component,
	lessonplan: lessonplan.Component,
	feedback: feedback.Component,
	setup: setup.Component,
	active: bool,
}

start :: proc(owner: rawptr,skill,level,version: string) -> string {
	return assessment.open_planned_skill((^assessment.Component)(owner),skill,level,version)
}

init :: proc(w: ^Workflow,db: ^store.Store,date: string,options := Options{}) -> (err: string) {
	if db==nil || w.active { return "Instructor workflow unavailable" }
	n := &w.n
	if !nav.init(n,date) { return "Screen memory unavailable" }
	w.active = true
	defer if err!="" { destroy(w) }
	classes.init(&w.classes,n,db)
	w.classes.owner,w.classes.logout = options.owner,options.logout
	w.classes.sync_notice = nav.frame_store(n,options.sync_notice)
	attendance.init(&w.attendance,n,db)
	assessment.init(&w.assessment,n,db)
	lessonplan.init(&w.lessonplan,n,db)
	w.lessonplan.owner,w.lessonplan.start = &w.assessment,start
	feedback.init(&w.feedback,n,db)
	setup.init(&w.setup,n,db)
	w.setup.owner,w.setup.server,w.setup.save_server = options.owner,options.server,options.save_server
	if options.async_saves && !nav.enable_async_saves(n,db) { return "Save worker unavailable" }
	if problem := nav.refresh(n); problem!="" { return strings.clone(problem,context.temp_allocator) }
	return ""
}

// Detach the view first. Shutdown joins pending writes before releasing state.
destroy :: proc(w: ^Workflow) {
	if !w.active { return }
	nav.destroy(&w.n)
	assessment.destroy(&w.assessment)
	w^ = {}
}
