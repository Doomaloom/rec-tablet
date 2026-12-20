package extract_curriculum

import "core:strings"
import "core:encoding/entity"
import "core:slice"
import "core:fmt"
import c "../../curriculum"

Heading :: struct {number,name:string}
Section :: struct {
	using heading: Heading,
	lines: [dynamic]string,
}
Template :: struct {
	columns: [dynamic]Heading,
	sections: [dynamic]Section,
	references: [dynamic]string,
}

clean :: proc(s:string) -> string {
	text,_ := strings.replace_all(s,"\x1e"," ")
	return strings.join(strings.fields(text)," ")
}

digits :: proc(s:string) -> string {
	i := 0
	for i < len(s) && s[i]>='0' && s[i]<='9' { i+=1 }
	return s[:i]
}

heading :: proc(raw:string) -> (Heading,bool) {
	s := clean(raw)
	i := len(digits(s))
	if i==0 { return {},false }
	if i<len(s) && s[i]>='a' && s[i]<='z' { i+=1 }
	rest := strings.trim_space(s[i:])
	if len(rest)<2 || rest[0]!='.' { return {},false }
	name := strings.trim_space(rest[1:])
	return {s[:i],name}, name!=""
}

// Read one template tag or text run. Only classes are meaningful for these
// printed sheets. Ignore comments and don't split quoted attributes at '>'.
token :: proc(input:^string) -> (tag,classes,text:string) {
	s := input^
	if s[0]!='<' {
		i := strings.index_byte(s,'<')
		if i<0 { i=len(s) }
		input^=s[i:]
		text,_,_=entity.unescape_html(s[:i])
		return
	}
	if strings.has_prefix(s,"<!--") {
		i := strings.index(s,"-->")
		input^ = i<0 ? "" : s[i+3:]
		return
	}
	q:byte
	i:=1
	for ;i<len(s);i+=1 {
		if q!=0 {
			if s[i]==q { q=0 }
		} else if (s[i]=='"' || s[i]==39) && strings.has_suffix(strings.trim_space(s[:i]),"=") { q=s[i] }
		else if s[i]=='>' { break }
	}
	if i==len(s) { input^=""; return }
	input^=s[i+1:]
	body := strings.trim_suffix(strings.trim_space(s[1:i]),"/")
	n := strings.index_any(body," \r\n\t\f")
	if n<0 { n=len(body) }
	tag = strings.to_lower(body[:n])
	classes = class_attribute(body[n:])
	return
}

class_attribute :: proc(attributes: string) -> string {
	space :: " \t\r\n\f"
	rest := strings.trim_left(attributes, space)
	for len(rest)>0 {
		n := strings.index_any(rest, space+"=")
		if n<0 { return "" }
		name := rest[:n]
		rest = strings.trim_left(rest[n:], space)
		if !strings.has_prefix(rest, "=") { continue }
		rest = strings.trim_left(rest[1:], space)
		if len(rest)==0 { return "" }
		value: string
		if rest[0]=='"' || rest[0]==39 {
			end := strings.index_byte(rest[1:],rest[0])
			if end<0 { return "" }
			value,rest = rest[1:1+end],rest[2+end:]
		} else {
			end := strings.index_any(rest, space)
			if end<0 { end=len(rest) }
			value,rest = rest[:end],rest[end:]
		}
		if strings.equal_fold(name,"class") { return value }
		rest = strings.trim_left(rest, space)
	}
	return ""
}

flush :: proc(body:^strings.Builder,section:^Section) {
	if section!=nil {
		for line in strings.split(strings.to_string(body^),"\x1e") {
			if s:=clean(line); s!="" { append(&section.lines,s) }
		}
	}
	strings.builder_reset(body)
}

read_template :: proc(raw:string) -> (out:Template) {
	input:=raw
	cell,after,paragraph,private_block,strong:bool
	depth:=0
	label,bold,body,ref:strings.Builder
	section:^Section
	for len(input)>0 {
		tag,classes,text:=token(&input)
		names:=strings.fields(classes)
		if slice.contains(names,"private-skill-block") { private_block=true }
		if tag=="/div" { private_block=false }
		if private_block && tag=="strong" { strong=true; strings.builder_reset(&ref) }
		if strong {
			strings.write_string(&ref,text)
			if tag=="/strong" { append(&out.references,clean(strings.to_string(ref))); strong=false }
		}
		if slice.contains(names,"break-before-page") { after=true }
		if !after {
			if tag=="td" && slice.contains(names,"rotate-cell") { cell=true; strings.builder_reset(&label) }
			if cell {
				strings.write_string(&label,text)
				if tag=="/td" {
					if h,ok:=heading(strings.to_string(label)); ok { append(&out.columns,h) }
					cell=false
				}
			}
			continue
		}
		if tag=="p" || tag=="/p" {
			flush(&body,section)
			section=nil
			paragraph=tag=="p"
			depth=0
			continue
		}
		if !paragraph { continue }
		switch tag {
		case "b","strong":
			if depth==0 { strings.builder_reset(&bold) }
			depth+=1
		case "/b","/strong":
			if depth==0 { continue }
			depth-=1
			if depth!=0 { continue }
			value:=strings.to_string(bold)
			if h,ok:=heading(value); ok {
				flush(&body,section)
				append(&out.sections,Section{heading=h})
				section=&out.sections[len(out.sections)-1]
			} else { strings.write_string(&body,value) }
		case:
			if tag=="br" { text="\x1e" }
			strings.write_string(depth>0 ? &bold : &body,text)
		}
	}
	flush(&body,section)
	return
}

marker :: proc(s:string) -> string {
	if strings.has_prefix(s,"•") { return "•" }
	if strings.has_prefix(s,"-") { return "-" }
	return ""
}

plain_group :: proc(s:string) -> bool {
	switch strings.to_lower(s) {
	case "front crawl","back crawl","breaststroke","warm-up:","work set:","cool down:",
	     "swim with a buddy","wear a lifejacket","check the ice","swim to survive","within arms' reach",
	     "forward roll entry wearing pfd","front crawl wearing pfd (5 m)","back crawl wearing pfd (5 m)":
		return true
	}
	return false
}

back_skill :: proc(id:string, part:Section) -> c.Skill {
	s:=c.Skill{id=id,number=part.number,name=part.name,source_lines=part.lines[:]}
	if id=="Splash7:16" && len(s.source_lines)>0 {
		s.name=fmt.aprintf("%s %s",s.name,s.source_lines[0])
		s.source_lines=s.source_lines[1:]
	}
	water:=strings.contains(strings.to_lower(s.name),"water smart")
	group:[]string
	group_marker:string
	fresh:=false
	subs:[dynamic]c.Subskill
	for line,i in s.source_lines {
		m:=marker(line)
		label:=strings.trim_space(strings.trim_prefix(line,m))
		next:=i+1<len(s.source_lines) ? marker(s.source_lines[i+1]) : ""
		kick:=id=="TeenAdult2:14" && m=="•" && strings.has_prefix(label,"Continuous, rhythmic flutter kick")
		repeated:=water && m!="" && len(group)>0 && strings.equal_fold(group[0],label)
		if !kick && !repeated && (plain_group(label) || m=="•" && next=="-" && !water) {
			group=make([]string,1)
			group[0]=label
			group_marker=m
			fresh=true
			continue
		}
		if m=="" && label!="Selection of appropriate procedures:" && len(subs)>0 && !fresh &&
		   !strings.has_prefix(strings.to_lower(label),"participation") {
			last:=&subs[len(subs)-1]
			last.text=fmt.aprintf("%s %s",last.text,label)
			continue
		}
		if m!="" && m==group_marker && !water && !kick { group=nil; group_marker="" }
		append(&subs,c.Subskill{fmt.aprintf("%s:%d",id,len(subs)+1),label,group})
		fresh=false
	}
	s.subskills=subs[:]
	return s
}
