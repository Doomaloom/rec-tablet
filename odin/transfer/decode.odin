package transfer

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:os"
import "core:strings"
import "core:unicode/utf8"

// Retain exact workout JSON (including null) and measure the package within
// the redemption envelope before decoding. The enclosing input is validated.
@(private)
read_raw :: proc(p: ^json.Parser, v: any) -> json.Unmarshal_Error {
	start := p.curr_token.offset
	depth := 0
	for {
		tok, err := json.advance_token(p)
		if err != nil { return err }
		#partial switch tok.kind {
		case .Open_Brace, .Open_Bracket: depth += 1
		case .Close_Brace, .Close_Bracket: depth -= 1
		case .EOF, .Invalid: return .Invalid_Data
		}
		if depth <= 0 { break }
	}
	(^Raw_JSON)(v.data)^ = Raw_JSON(strings.clone(strings.trim_space(p.tok.data[start:p.curr_token.offset])))
	return nil
}

@(private)
write_raw :: proc(w: io.Writer, v: any, opt: ^json.Marshal_Options) -> json.Marshal_Error {
	_, err := io.write_string(w, string(v.(Raw_JSON)))
	if err != nil { return err }
	return nil
}

@(private)
read_rows :: proc(p: ^json.Parser, v: any) -> json.Unmarshal_Error {
	// A scheduled lesson may contain zero rows, but rows must be present.
	if p.curr_token.kind == .Null { json.advance_token(p); return nil }
	tmp: [dynamic]PlannedRow
	json.unmarshal_value(p, any{&tmp, typeid_of([dynamic]PlannedRow)}) or_return
	if len(tmp) == 0 { reserve(&tmp,1) }
	(^[]PlannedRow)(v.data)^ = tmp[:]
	return nil
}

@(private)
decoders: map[typeid]json.User_Unmarshaler
@(private)
encoders: map[typeid]json.User_Marshaler

@(init,private)
init_json :: proc "contextless" () { context = runtime.default_context();
	json.set_user_unmarshalers(&decoders)
	json.set_user_marshalers(&encoders)
	decoders[JSON_Integer] = read_integer
	decoders[Raw_JSON] = read_raw
	decoders[[]PlannedRow] = read_rows
	encoders[Raw_JSON] = write_raw
	decoders[LessonDates] = read_dates
	encoders[LessonDates] = write_dates
	encoders[^string] = write_optional
	encoders[^SyncIdentity] = write_optional
	encoders[^[]LessonPlan] = write_optional
}

@(fini,private)
finish_json :: proc "contextless" () { context = runtime.default_context(); delete(decoders); delete(encoders) }

@(private)
decode :: proc(data: string, out: ^$T) -> bool {
	return !strings.contains(data,"\x00") && json.unmarshal(transmute([]byte)data, out, .JSON,
		flags={.Allow_Duplicate_Fields,.Disallow_Integer_Wrap}) == nil
}

// Use an arena for the decoded package and its working storage. No input
// buffer or network response needs to be retained after decoding.
decode_package :: proc(data: []byte) -> (ClassPackage, string) {
	if len(data) > MAX_PACKAGE_BYTES { return {}, "class package is too large (maximum 10 MB)" }
	if !utf8.valid_string(string(data)) { return {}, "the selected file is not valid UTF-8 JSON" }
	invalid :: "invalid class package JSON"
	wire: struct {
		sync: Raw_JSON,
		schemaVersion: JSON_Integer,
		kind, datasetId, instructor: string,
		courses: []struct {
			lessonPlans, location: Raw_JSON,
			sourceId, name, level, startTime: string,
			lessonDates: LessonDates,
			swimmers: Raw_JSON,
		},
	}
	if !decode(string(data), &wire) { return {}, invalid }
	p := ClassPackage{schema_version=int(wire.schemaVersion), kind=wire.kind, dataset_id=wire.datasetId, instructor=wire.instructor}
	if wire.sync != "" && wire.sync != "null" {
		p.sync = new(SyncIdentity)
		if !decode(string(wire.sync),p.sync) { return {}, invalid }
	}
	p.courses = make([]ClassInput,len(wire.courses))
	for c,i in wire.courses {
		out := &p.courses[i]
		out^ = {source_id=c.sourceId, name=c.name, level=c.level, start_time=c.startTime, lesson_dates=c.lessonDates}
		if c.location == "null" { return {}, "location must be text" }
		if c.location != "" && !decode(string(c.location),&out.location) { return {}, invalid }
		if c.lessonPlans != "" && c.lessonPlans != "null" {
			out.lesson_plans = new([]LessonPlan)
			if !decode(string(c.lessonPlans),out.lesson_plans) { return {}, invalid }
		}
		swimmers: []struct { sourceId, name: string, level: Raw_JSON }
		if c.swimmers == "" || c.swimmers == "null" {
			return {}, "swimmers must be a list with at most 500 entries"
		}
		if !decode(string(c.swimmers), &swimmers) { return {}, invalid }
		out.swimmers = make([]SwimmerInput,max(1,len(swimmers)))[:len(swimmers)]
		for s,j in swimmers {
			item := &out.swimmers[j]
			item^ = {source_id=s.sourceId,name=s.name}
			if s.level == "null" { return {}, "level must be nonempty text when provided" }
			if s.level != "" {
				item.level = new(string)
				if !decode(string(s.level),item.level) { return {}, invalid }
			}
		}
	}
	return p, ""
}

read_package :: proc(path: string) -> (ClassPackage,string) {
	f, err := os.open(path,{.Read})
	if err != nil { return {},fmt.aprintf("%s: %v",path,err) }
	defer os.close(f)
	buf := make([]byte,MAX_PACKAGE_BYTES+1)
	defer delete(buf)
	n, read_err := os.read_full(f,buf)
	if read_err != nil && read_err != .EOF { return {},fmt.aprintf("%s: %v",path,read_err) }
	return decode_package(buf[:n])
}

@(private)
write_optional :: proc(w:io.Writer,v:any,opt:^json.Marshal_Options) -> json.Marshal_Error {
	switch ptr in v {
	case ^string: if ptr!=nil { return json.marshal_to_writer(w,ptr^,opt^) }
	case ^SyncIdentity: if ptr!=nil { return json.marshal_to_writer(w,ptr^,opt^) }
	case ^[]LessonPlan: if ptr!=nil { return json.marshal_to_writer(w,ptr^,opt^) }
	}
	return json.marshal_to_writer(w,json.Null{},opt^)
}

// Preserve the distinction between a missing schedule and an empty array.
@(private)
read_dates :: proc(p:^json.Parser,v:any) -> json.Unmarshal_Error {
	if p.curr_token.kind==.Null { json.advance_token(p); return nil }
	dates:[]string
	json.unmarshal_value(p,any{&dates,typeid_of([]string)}) or_return
	if len(dates)==0 { dates=make([]string,1)[:0] }
	(^LessonDates)(v.data)^=LessonDates(dates)
	return nil
}

@(private)
write_dates :: proc(w:io.Writer,v:any,opt:^json.Marshal_Options) -> json.Marshal_Error {
	dates:=v.(LessonDates)
	if raw_data(dates)==nil { return json.marshal_to_writer(w,json.Null{},opt^) }
	return json.marshal_to_writer(w,([]string)(dates),opt^)
}

// The default decoder coerces strings and integral floats to integers.
// Versions and durations must be literal JSON integers on the wire.
@(private)
read_integer :: proc(p: ^json.Parser, v: any) -> json.Unmarshal_Error {
	if p.curr_token.kind != .Integer { return .Invalid_Data }
	return json.unmarshal_value(p, any{v.data, typeid_of(int)})
}
