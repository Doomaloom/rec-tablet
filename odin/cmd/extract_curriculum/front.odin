package extract_curriculum

import "core:fmt"
import "core:strings"
import c "../../curriculum"

legacy_split :: proc(id:string) -> bool {
	switch id {
	case "Splash1:10","Splash2A:8","Splash2B:8","Splash3:10","Splash4:7","Splash5:8","Splash6:8",
	     "Splash7:8","Splash8:7","Splash9:9","TeenAdult1:12","TeenAdult1:15","TeenAdult2:14","TeenAdult3:9":
		return true
	}
	return false
}

alnum :: proc(r:rune) -> bool { return r>='a' && r<='z' || r>='0' && r<='9' }

slug :: proc(s:string) -> string {
	b:strings.Builder
	dash:=false
	for r in strings.to_lower(s) {
		if !alnum(r) { dash=len(b.buf)>0; continue }
		if dash { strings.write_byte(&b,'-'); dash=false }
		strings.write_rune(&b,r)
	}
	return strings.to_string(b)
}

positions :: proc(s:string) -> (first:string,multiple:bool) {
	start:=0
	for i in 0..=len(s) {
		if i<len(s) && (alnum(rune(s[i])) || s[i]=='_') { continue }
		word:=s[start:i]
		if word=="front" || word=="back" || word=="side" {
			if first=="" { first=word }
			if first!=word { multiple=true }
		}
		start=i+1
	}
	return
}

component :: proc(s:string) -> string {
	lower:=strings.to_lower(s)
	if strings.contains(lower,"water smart") {
		for key in ([5]string{"within arms","wear a lifejacket","swim with a buddy","check the ice","swim to survive"}) {
			if strings.contains(lower,key) { return key }
		}
	}
	if strings.contains(lower,"breaststroke") { return "breaststroke" }
	first,_:=positions(lower)
	return first
}

matches :: proc(s,key:string) -> bool {
	lower:=strings.to_lower(s)
	if key=="front" || key=="back" || key=="side" {
		first,_:=positions(lower)
		return first==key
	}
	return strings.contains(lower,key)
}

include :: proc(source:c.Skill,col:Heading,key:string,sub:c.Subskill,j:int) -> bool {
	if source.id=="Splash2B:2" {
		return j==0 || col.number=="2a" && j==1 || col.number=="2b" && j==2
	}
	first,multiple:=positions(strings.to_lower(sub.text))
	if len(sub.group)>0 && key!="" {
		group:=sub.group[0]
		if component(group)!="" || strings.contains(strings.to_lower(col.name),"water smart") {
			return matches(group,key)
		}
		return first=="" || first==key
	}
	if key=="front" || key=="back" || key=="side" {
		return multiple || first=="" || first==key
	}
	return true
}

numbered :: proc(id:string,counts:^map[string]int) -> string {
	counts[id]+=1
	if counts[id]>1 { return fmt.aprintf("%s-%d",id,counts[id]) }
	return id
}

display_name :: proc(s:string) -> string {
	b:strings.Builder
	for r,i in s {
		if i>0 && s[i-1]>='a' && s[i-1]<='z' && (r>='A' && r<='Z' || r>='0' && r<='9') {
			strings.write_byte(&b,' ')
		}
		strings.write_rune(&b,r)
	}
	return strings.to_string(b)
}

extract :: proc(filename:string,data:[]byte) -> (c.Level,string) {
	id:=strings.trim_suffix(filename,".html")
	level:=c.Level{id=id,name=display_name(id),source=filename,source_sha256=digest(data),kind="curriculum"}
	t:=read_template(string(data))
	if id=="SplashPrivate" {
		level.kind="level-reference"
		level.references=t.references[:]
		return level,""
	}
	if len(t.columns)==0 { return {},fmt.aprintf("%s: no front-page skill columns",id) }
	back:[dynamic]c.Skill
	index:map[string]int
	duplicates:=make(map[string]int)
	for section in t.sections {
		key:=numbered(fmt.aprintf("%s:%s",id,section.number),&duplicates)
		s:=back_skill(key,section)
		if len(s.subskills)==0 { return {},fmt.aprintf("%s: missing assessable criteria",key) }
		for sub in s.subskills { if sub.text=="" { return {},fmt.aprintf("%s: empty criterion",key) } }
		index[key]=len(back)
		append(&back,s)
	}
	sources:=make([]int,len(t.columns))
	uses:=make([]int,len(back))
	for col,i in t.columns {
		key:=fmt.aprintf("%s:%s",id,col.number)
		if key=="Splash2B:8c" { key="Splash2B:8-2" }
		if key not_in index { key=fmt.aprintf("%s:%s",id,digits(col.number)) }
		if key not_in index { return {},fmt.aprintf("%s:%s: no back-page requirements",id,col.number) }
		sources[i]=index[key]
		uses[sources[i]]+=1
	}
	level.skills=make([]c.Skill,len(t.columns))
	seen:=make(map[string]int)
	used:map[string]bool
	for col,i in t.columns {
		src:=back[sources[i]]
		split:=uses[sources[i]]>1
		key:=component(col.name)
		sid:=fmt.aprintf("%s:%s",id,col.number)
		if split && legacy_split(src.id) {
			for sub in src.subskills {
				if len(sub.group)>0 && matches(sub.group[0],key) {
					sid=fmt.aprintf("%s-%s",src.id,slug(sub.group[0]))
					break
				}
			}
		}
		sid=numbered(sid,&seen)
		subs:[dynamic]c.Subskill
		for sub,j in src.subskills {
			if split && !include(src,col,key,sub,j) { continue }
			used[sub.id]=true
			item:=sub
			item.id=fmt.aprintf("%s:%d",sid,len(subs)+1)
			append(&subs,item)
		}
		if len(subs)==0 { return {},fmt.aprintf("%s: no matching back-page subskills",sid) }
		level.skills[i]={sid,col.number,col.name,src.id,src.name,src.source_lines,subs[:]}
	}
	unmapped:[dynamic]c.Subskill
	for s in back {
		for sub in s.subskills { if !used[sub.id] { append(&unmapped,sub) } }
	}
	level.unmapped_subskills=unmapped[:]
	return level,""
}
