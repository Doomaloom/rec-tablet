package repository_transfer

import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import c "../../curriculum"
import wire "../../transfer"
import st "../store"

import_file :: proc(s: ^st.Store,path: string) -> (int,string) {
	p,err := wire.read_package(path)
	if err != "" { return 0,err }
	return import_package(s,p)
}

@(private)
valid_time :: proc(value: string) -> bool {
	if len(value)!=5 || value[2]!=':' { return false }
	for ch,i in value {
		if i!=2 && (ch<'0' || ch>'9') { return false }
	}
	return value[:2]<"24" && value[3:]<"60"
}

// Clone only the mutable layers of a class package. Keep lesson plans, sync
// identity and credentials borrowed while normalizing a private roster.
@(private)
normalize :: proc(cat: ^c.Catalog,source: wire.ClassPackage) -> (p: wire.ClassPackage,err: string) {
	p = source
	if p.dataset_id,err = wire.text(p.dataset_id,"datasetId"); err!="" { return }
	if p.instructor,err = wire.text(p.instructor,"instructor"); err!="" { return }
	if len(p.courses)<1 || len(p.courses)>1000 { return {},"courses must contain between 1 and 1000 courses" }
	p.courses = slice.clone(source.courses)
	courses: map[string]bool
	names: map[string]string
	for &course in p.courses {
		if course.source_id,err = wire.text(course.source_id,"sourceId"); err!="" { return }
		if courses[course.source_id] { return {},fmt.aprintf("duplicate course sourceId: %s",course.source_id) }
		courses[course.source_id] = true
		if course.name,err = wire.text(course.name,"name"); err!="" { return }
		if course.level,err = wire.text(course.level,"level"); err!="" { return }
		course.level = c.normalize_level(cat,course.level)
		if course.start_time,err = wire.text(course.start_time,"startTime"); err!="" { return }
		if !valid_time(course.start_time) { return {},"startTime must use 24-hour HH:MM" }
		if utf8.rune_count(course.location)>1000 { return {},"location must be text (maximum 1000 characters)" }
		if len(course.lesson_dates)<1 || len(course.lesson_dates)>366 { return {},"each course needs 1–366 lessonDates" }
		dates: map[string]bool
		for date in course.lesson_dates {
			if err = wire.date(date); err!="" { return }
			if dates[date] { return {},"duplicate lesson date in a course" }
			dates[date] = true
		}
		if err = wire.validate_lesson_plans(course); err!="" { return }
		if raw_data(course.swimmers)==nil || len(course.swimmers)>500 { return {},"swimmers must be a list with at most 500 entries" }
		course.swimmers = slice.clone(course.swimmers)
		ids: map[string]bool
		for &pupil in course.swimmers {
			if pupil.source_id,err = wire.text(pupil.source_id,"sourceId"); err!="" { return }
			if pupil.name,err = wire.text(pupil.name,"name"); err!="" { return }
			level := course.level
			if pupil.level!=nil {
				if course.level=="SplashPrivate" && strings.trim_space(pupil.level^)=="" {
					level = ""
				} else {
					if level,err = wire.text(pupil.level^,"level"); err!="" { return }
					level = c.normalize_level(cat,level)
				}
			}
			if ids[pupil.source_id] || (pupil.source_id in names && names[pupil.source_id]!=pupil.name) {
				return {},fmt.aprintf("ambiguous swimmer sourceId %s; use unique durable identifiers",pupil.source_id)
			}
			if level=="SplashPrivate" {
				if course.level!="SplashPrivate" { return {},fmt.aprintf("assign %s an actual swimmer level; SplashPrivate is a multi-level reference",pupil.name) }
				level = ""
			}
			pupil.level = new(string)
			pupil.level^ = level
			ids[pupil.source_id] = true
			names[pupil.source_id] = pupil.name
		}
	}
	return
}

import_package :: proc(s: ^st.Store,source: wire.ClassPackage) -> (count: int,err: string) {
	if source.schema_version!=1 { return 0,"expected a class package with schemaVersion 1" }
	if source.kind!="rec-tablet-classes" { return 0,"choose a rec-tablet-classes JSON package, not an export or raw roster" }
	if err = validate_sync_profile(s,source); err!="" { return 0,err }
	p,e := normalize(&s.bundle.current,source)
	if e!="" { return 0,e }
	if err = st.begin(s); err!="" { return 0,err }
	defer if err!="" { st.rollback(s) }
	dataset,problem := st.meta(s,"dataset_id")
	if problem!="" { return 0,problem }
	if dataset!="" && dataset!=p.dataset_id { return 0,"this device already has another dataset; use the original datasetId or a separate database" }
	err = st.exec(s,"INSERT OR REPLACE INTO meta VALUES ('dataset_id',?),('instructor',?)",p.dataset_id,p.instructor)
	if err!="" { return 0,err }
	for course in p.courses {
		if err = import_course(s,p.dataset_id,course,p.credentials!=nil && p.sync!=nil); err!="" { return 0,err }
	}
	if err = st.exec(s,"INSERT OR REPLACE INTO meta VALUES ('last_import',?)",st.now()); err!="" { return 0,err }
	if err = bind_identity(s,p); err!="" { return 0,err }
	if err = st.commit(s); err!="" { return 0,err }
	return len(p.courses),""
}

@(private)
import_course :: proc(s: ^st.Store,dataset: string,course: wire.ClassInput,trusted: bool) -> string {
	row,err := st.one(s,`INSERT INTO courses VALUES (?,?,?,?,?,?,?,?) ON CONFLICT(dataset_id,source_id)
		DO UPDATE SET name=excluded.name,level=excluded.level,time=excluded.time,location=excluded.location RETURNING id`,
		st.id(),dataset,course.source_id,course.name,course.level,course.start_time,course.location,s.bundle.current.version)
	if err!="" { return err }
	id := st.str(row,"id")
	if err = st.exec(s,"UPDATE enrollments SET active=0 WHERE course_id=?",id); err!="" { return err }
	for pupil in course.swimmers {
		person,e := st.one(s,`INSERT INTO swimmers VALUES (?,?,?,?) ON CONFLICT(dataset_id,source_id)
			DO UPDATE SET name=excluded.name WHERE swimmers.name=excluded.name OR ? RETURNING id`,
			st.id(),dataset,pupil.source_id,pupil.name,trusted)
		if e==st.NOT_FOUND { return fmt.aprintf("source ID %s now names a different swimmer; resolve the identity before importing",pupil.source_id) }
		if e!="" { return e }
		err = st.exec(s,`INSERT INTO enrollments VALUES (?,?,?,?,1) ON CONFLICT(course_id,swimmer_id)
			DO UPDATE SET level=excluded.level,active=1`,st.id(),id,st.str(person,"id"),pupil.level^)
		if err!="" { return err }
	}
	for date in course.lesson_dates {
		if err = st.exec(s,"INSERT OR IGNORE INTO lessons VALUES (?,?,?)",st.id(),id,date); err!="" { return err }
	}
	if course.lesson_plans!=nil {
		err = st.exec(s,"DELETE FROM lesson_plans WHERE lesson_id IN (SELECT id FROM lessons WHERE course_id=?)",id)
		if err!="" { return err }
		for plan in course.lesson_plans^ {
			body,status := json.marshal(plan)
			if status!=nil { return "invalid lesson plan" }
			err = st.exec(s,"INSERT INTO lesson_plans SELECT id,? FROM lessons WHERE course_id=? AND date=?",string(body),id,plan.date)
			if err!="" { return err }
		}
	}
	return ""
}
