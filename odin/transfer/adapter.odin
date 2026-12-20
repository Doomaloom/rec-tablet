package transfer

import "core:strings"
@(private)
Student :: struct {
	sourceId,name,level:string,
	waitlist:bool,
}

adapt :: proc(data:[]byte,dataset,instructor:string) -> (ClassPackage,string) {
	rosters:[]struct {
		sourceId,serviceName,level,startTime24,location:string,
		lessonDates:LessonDates,
		students:Raw_JSON,
	}
	if !decode(string(data),&rosters) || len(data)==0 || strings.trim_space(string(data))=="null" {
		return {},"expected a JSON array of annotated ClassRoster objects"
	}
	p:=ClassPackage{schema_version=1,kind="rec-tablet-classes",dataset_id=dataset,instructor=instructor,
	                courses=make([]ClassInput,len(rosters))}
	for r,i in rosters {
		for value,j in ([4]string{r.sourceId,r.serviceName,r.level,r.startTime24}) {
			keys := [4]string{"sourceId","serviceName","level","startTime24"}
			if _,err:=text(value,keys[j]); err!="" { return {},err }
		}
		students:[]Student
		if r.students=="" || r.students=="null" || !decode(string(r.students),&students) {
			return {},"each ClassRoster needs a students array"
		}
		swimmers:=make([dynamic]SwimmerInput,0,max(1,len(students)))
		for s in students {
			if s.waitlist { continue }
			if _,err:=text(s.sourceId,"sourceId"); err!="" { return {},err }
			if _,err:=text(s.name,"name"); err!="" { return {},err }
			level:=new(string)
			level^=s.level if s.level!="" else r.level
			append(&swimmers,SwimmerInput{s.sourceId,s.name,level})
		}
		p.courses[i]={source_id=r.sourceId,name=r.serviceName,level=r.level,start_time=r.startTime24,
		              location=r.location,lesson_dates=r.lessonDates,swimmers=swimmers[:]}
	}
	return p,""
}
