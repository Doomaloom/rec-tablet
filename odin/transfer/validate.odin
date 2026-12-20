package transfer

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"

text :: proc(value,key:string) -> (string,string) {
	s := strings.trim_space(value)
	if s=="" || utf8.rune_count(value)>1000 {
		return "",fmt.aprintf("%s must be a nonempty string (maximum 1000 characters)",key)
	}
	return s,""
}

date :: proc(value:string) -> string {
	msg :: "lesson dates must use YYYY-MM-DD"
	if len(value)!=10 || value[4]!='-' || value[7]!='-' { return msg }
	n := 0
	for ch,i in value {
		if i==4 || i==7 { continue }
		if ch<'0' || ch>'9' { return msg }
		n=n*10+int(ch-'0')
	}
	y,m,d := n/10000,n/100%100,n%100
	days := [13]int{0,31,28,31,30,31,30,31,31,30,31,30,31}
	if y%4==0 && (y%100!=0 || y%400==0) { days[2]=29 }
	if y==0 || m>12 || d<1 || d>days[m] { return msg }
	return ""
}

title :: proc(row: PlannedRow) -> string {
	if skill:=strings.trim_space(row.skill); skill!="" { return skill }
	body:=row.activity
	for a in row.activities {
		if strings.trim_space(a.text)!="" { body=a.text; break }
	}
	for line in strings.split(body,"\n") {
		s:=strings.join(strings.fields(line)," ")
		if s=="" { continue }
		if utf8.rune_count(s)>60 {
			count:=0
			for _,i in s { if count==59 { return fmt.aprintf("%s…",strings.trim_space(s[:i])) }; count+=1 }
		}
		return s
	}
	return ""
}

validate_lesson_plans :: proc(course:ClassInput) -> string {
	if course.lesson_plans==nil { return "" }
	if len(course.lesson_plans^)>366 { return "too many lesson plans" }
	seen:map[string]bool
	for plan in course.lesson_plans^ {
		if date(plan.date)!="" || !slice.contains(course.lesson_dates,plan.date) || seen[plan.date] ||
		   len(plan.curriculum_level)>100 || raw_data(plan.rows)==nil || len(plan.rows)>200 {
			return "invalid lesson plan date or rows"
		}
		seen[plan.date]=true
		for r in plan.rows {
			if len(r.skill)>2000 || len(r.skill_id)>200 || len(r.activity)>10000 || len(r.location)>100 ||
			   r.duration<1 || r.duration>240 || len(r.equipment)>50 || len(r.activities)>100 {
				return "invalid planned skill"
			}
			equipment:map[string]bool
			for item in r.equipment {
				key:=strings.to_lower(strings.trim_space(item))
				if key=="" || utf8.rune_count(item)>100 || equipment[key] { return "invalid planned equipment" }
				equipment[key]=true
			}
			texts:=make([]string,len(r.activities))
			for a,i in r.activities {
				if (a.kind!="library" && a.kind!="custom") || strings.trim_space(a.text)=="" || len(a.text)>10000 {
					return "invalid planned activity"
				}
				texts[i]=a.text
			}
			if len(texts)>0 && (strings.join(texts,"\n\n")!=r.activity || len(r.workout)>0) {
				return "inconsistent planned activities"
			}
		}
	}
	return ""
}
