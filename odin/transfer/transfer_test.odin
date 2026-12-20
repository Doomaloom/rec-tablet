package transfer

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:testing"

@(test)
roster :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	raw:=`[{"sourceId":"c","serviceName":"Pool","level":"A","startTime24":"12:00","students":[{"sourceId":"s","name":"Student","phone":"exclude"},{"waitlist":true},{"sourceId":"z","name":"Second","level":"B"}]}]`
	p,msg:=adapt(transmute([]byte)raw,"dataset","Teacher")
	if !testing.expect(t,msg=="" && len(p.courses)==1,msg) { return }
	ss:=p.courses[0].swimmers
	testing.expect(t,len(ss)==2 && ss[0].level^=="A" && ss[1].level^=="B")
	buf,e:=json.marshal(p)
	testing.expect(t,e==nil && !strings.contains(string(buf),"exclude"))
	back,err:=decode_package(buf)
	testing.expect(t,err=="" && back.courses[0].swimmers[0].source_id=="s")
	for bad in ([]string{" null ","{}","[{}]",`[{"sourceId":"c","serviceName":"P","level":"A","startTime24":"x","students":[{"name":"S"}]}]`}) {
		_,failure:=adapt(transmute([]byte)bad,"d","t")
		testing.expect(t,failure!="")
	}
}

@(test)
plans :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	for rows,i in ([]string{`[]`,`[{"duration":1,"workout": {"n": 2}}]`,`null`,`[{"duration":0}]`,
		`[{"duration":1,"equipment":["A"," a "]}]`,`[{"duration":1,"activities":[{"kind":"library","text":"jump"}]}]`}) {
		s:=fmt.aprintf(`{{"courses":[{{"swimmers":[],"lessonDates":["2024-02-29"],"lessonPlans":[{{"date":"2024-02-29","rows":%s}]}]}`,rows)
		p,msg:=decode_package(transmute([]byte)s)
		if !testing.expectf(t,msg=="" && len(p.courses)==1,"%s: %s",rows,msg) { continue }
		err:=validate_lesson_plans(p.courses[0])
		testing.expectf(t,(err=="")==(i<2),"%s: %s",rows,err)
		if i==1 {
			buf,e:=json.marshal(p)
			testing.expectf(t,e==nil && strings.contains(string(buf),`{"n": 2}`),"%s %v",buf,e)
		}
	}
	for s in ([]string{`{"courses":[{"location":null}]}`,`{"courses":[{"swimmers":[{"level":null}]}]}`,"\xff","{}\x00","{bad:1}"}) {
		_,err:=decode_package(transmute([]byte)s)
		testing.expect(t,err!="")
	}
	testing.expect(t,date("1900-02-29")!="" && date("2000-02-29")=="" && date("0000-01-01")!="")
	testing.expect(t,title({activity="\n  First   line\nsecond"})=="First line")
}

@(test)
redeem :: proc(t:^testing.T) {
	context.allocator=context.temp_allocator
	s:=`{"package":{"datasetId":"d","sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i"}},"sync":{"schemaVersion":1,"datasetId":"d","sessionId":"s","instructorId":"i","uploadToken":"secret","readToken":"private"}}`
	p,msg:=decode_shared_package(transmute([]byte)s,"https://example.invalid")
	if !testing.expect(t,msg=="" && p.credentials!=nil,msg) { return }
	buf,e:=json.marshal(p)
	testing.expect(t,e==nil && !strings.contains(string(buf),"secret") && !strings.contains(string(buf),"private"))
	for bad in ([]string{"<html>","{}",`{"package":{},"sync":{}}`}) {
		_,err:=decode_shared_package(transmute([]byte)bad,"")
		testing.expect(t,err!="")
	}
	testing.expect(t,redeem_error(429)==TOO_MANY_TRIES && redeem_error(403)==CODE_NOT_RECOGNISED && redeem_error(500)==SHARE_FAILED)
	_,err:=fetch_shared_package("http://remote.invalid","012345")
	testing.expect(t,err=="share servers must use HTTPS except for localhost development")
}

@(test)
required_swimmers :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for input in ([]string{`{"courses":[{}]}`, `{"courses":[{"swimmers":null}]}`}) {
		_, err := decode_package(transmute([]byte)input)
		testing.expect(t, err != "")
	}
	input := `{"courses":[{"swimmers":[]}]}`
	p, err := decode_package(transmute([]byte)input)
	testing.expect(t, err == "" && len(p.courses) == 1 && raw_data(p.courses[0].swimmers) != nil && len(p.courses[0].swimmers) == 0)
	roster := `[{"sourceId":"c","serviceName":"Pool","level":"A","startTime24":"12:00","students":[{"waitlist":true}]}]`
	a, msg := adapt(transmute([]byte)roster, "demo", "Teacher")
	testing.expect(t, msg == "" && len(a.courses) == 1 && raw_data(a.courses[0].swimmers) != nil && len(a.courses[0].swimmers) == 0)
}

@(test)
integer_tokens :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for value in ([]string{"1",`"1"`,"1.0","1e0","null","9223372036854775808"}) {
		for template in ([]string{
			`{"schemaVersion":X}`,
			`{"sync":{"schemaVersion":X}}`,
			`{"courses":[{"swimmers":[],"lessonPlans":[{"rows":[{"duration":X}]}]}]}`,
		}) {
			s,_ := strings.replace_all(template,"X",value)
			_,err := decode_package(transmute([]byte)s)
			testing.expectf(t,(err=="")==(value=="1"),"%s: %s",s,err)
		}
		wrapper := `{"package":{"sync":{"schemaVersion":1}},"sync":{"schemaVersion":X,"uploadToken":"a","readToken":"b"}}`
		s,_ := strings.replace_all(wrapper,"X",value)
		_,err := decode_shared_package(transmute([]byte)s,"https://example.invalid")
		testing.expectf(t,(err=="")==(value=="1"),"credentials %s: %s",value,err)
	}
}
