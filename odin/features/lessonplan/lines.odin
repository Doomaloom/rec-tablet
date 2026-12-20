package lessonplan

import "../../platform/fonts"

Line :: struct {
	value: string,
	y: f32,
	bold: bool,
}

// Probe at most 128 UTF-8 codepoints. Even for an unbroken word we never
// shape the full remaining paragraph or split a multibyte character.
next_line :: proc(f: ^fonts.Cache,rest: string,width: f32,bold: bool) -> (string,string) {
	rest:=rest
	for len(rest)>0 && rest[0]==' ' { rest=rest[1:] }
	if len(rest)==0 { return "","" }
	ends: [129]int
	count:=0
	for ch,i in rest {
		ends[count]=i
		if ch=='\n' || count==len(ends)-1 { break }
		count+=1
		ends[count]=len(rest)
	}
	end:=ends[count]
	if fonts.measure(f,rest[:end],20,bold)<=width {
		if end==len(rest) { return rest,"" }
		if rest[end]=='\n' { return rest[:end],rest[end+1:] }
	} else {
		lo,hi:=1,count
		for lo<hi {
			mid:=(lo+hi+1)/2
			if fonts.measure(f,rest[:ends[mid]],20,bold)<=width { lo=mid } else { hi=mid-1 }
		}
		end=ends[lo]
	}
	if end<len(rest) && rest[end]==' ' { return rest[:end],rest[end+1:] }
	for i:=end-1;i>0;i-=1 {
		if rest[i]==' ' { return rest[:i],rest[i+1:] }
	}
	return rest[:end],rest[end:]
}

measure_details :: proc(v: ^View,f: ^fonts.Cache) {
	if v.measured { return }
	y: f32=12
	for section,i in v.sections {
		if i>0 && (section.bold || !v.sections[i-1].bold) { y+=16 }
		rest:=section.value
		for rest!="" {
			line: string
			line,rest=next_line(f,rest,v.details.w-24,section.bold)
			append(&v.lines,Line{line,y,section.bold})
			y+=24
		}
	}
	v.max_scroll=max(0,y+12-v.details.h)
	v.measured=true
}

visible_lines :: proc(v: ^View) -> []Line {
	first,end:=0,len(v.lines)
	for first<end {
		mid:=(first+end)/2
		if v.lines[mid].y+24<=v.scroll { first=mid+1 } else { end=mid }
	}
	for end<len(v.lines) && v.lines[end].y<v.scroll+v.details.h { end+=1 }
	return v.lines[first:end]
}
