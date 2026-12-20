package domain

import "core:testing"
import c "../curriculum"

@(test)
rules :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b: c.Bundle
	if !testing.expect(t,c.init(&b)) { return }
	s := c.skill(&b.current,"Splash1:1")
	if !testing.expect(t,s != nil && len(s.subskills)==2) { return }
	a: map[string]string
	a["Splash1:1:1"]="successful"
	ok,err := assess(s,a)
	testing.expect(t,!ok && err==INCOMPLETE)
	a["other"]="successful"
	ok,err = assess(s,a)
	testing.expect(t,!ok && err==INCOMPLETE)
	delete_key(&a,"other")
	a["Splash1:1:2"]="not_yet"
	ok,err = assess(s,a)
	testing.expect(t,!ok && err=="" && len(remaining(s,a))==1)
	a["Splash1:1:2"]="successful"
	ok,err = assess(s,a)
	testing.expect(t,ok && err=="" && len(remaining(s,a))==0)
	testing.expect(t,validate_mark(s,"Splash1:1:1","unmarked")=="")
	testing.expect(t,validate_mark(s,"other","successful")!="")
	testing.expect(t,validate_mark(s,"Splash1:1:1","invalid")!="")
	testing.expect(t,validate_new_attempt(&b.current,"Splash1",s.id,true)=="")
	testing.expect(t,validate_new_attempt(&b.current,"Splash1",s.id,false)!="")
	testing.expect(t,validate_new_attempt(&b.current,"Splash3",s.id,true)!="")
	testing.expect(t,!calculate_progress(8,2).complete && calculate_progress(8,3).complete)
}
