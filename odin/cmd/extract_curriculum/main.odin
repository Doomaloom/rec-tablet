package extract_curriculum

import "core:os"
import "core:fmt"
import "core:strings"
import "core:slice"
import "core:encoding/json"
import "core:encoding/hex"
import "core:crypto/sha2"
import c "../../curriculum"
import "../../platform/files"

digest :: proc(data: []byte) -> string {
	ctx: sha2.Context_256
	sum: [32]byte
	sha2.init_256(&ctx)
	sha2.update(&ctx,data)
	sha2.final(&ctx,sum[:])
	return string(hex.encode(sum[:]))
}

// The historic version fingerprints sorted JSON with Python separators and
// ASCII escapes, independent of pretty printing or struct declaration order.
canonical :: proc(b:^strings.Builder,value:json.Value) {
	#partial switch v in value {
	case json.Object:
		keys:[dynamic]string
		for k in v { append(&keys,k) }
		slice.sort(keys[:])
		strings.write_byte(b,'{')
		for key,i in keys {
			if i>0 { strings.write_string(b,", ") }
			canonical(b,key)
			strings.write_string(b,": ")
			canonical(b,v[key])
		}
		strings.write_byte(b,'}')
	case json.Array:
		strings.write_byte(b,'[')
		for item,i in v {
			if i>0 { strings.write_string(b,", ") }
			canonical(b,item)
		}
		strings.write_byte(b,']')
	case json.String:
		strings.write_byte(b,'"')
		for r in v {
			switch r {
			case '"','\\': strings.write_byte(b,'\\'); strings.write_rune(b,r)
			case '\n': strings.write_string(b,`\n`)
			case '\r': strings.write_string(b,`\r`)
			case '\t': strings.write_string(b,`\t`)
			case '\b': strings.write_string(b,`\b`)
			case '\f': strings.write_string(b,`\f`)
			case:
				if r>0xffff {
					x:=int(r)-0x10000
					fmt.sbprintf(b,`\u%04x\u%04x`,0xd800+(x>>10),0xdc00+(x&1023))
				} else if r<32 || r>127 { fmt.sbprintf(b,`\u%04x`,int(r)) }
				else { strings.write_rune(b,r) }
			}
		}
		strings.write_byte(b,'"')
	case: panic("unexpected template field type")
	}
}

version :: proc(levels:[]c.Level) -> string {
	raw,err:=json.marshal(levels)
	if err!=nil { return "" }
	value,parse_err:=json.parse(raw)
	if parse_err!=nil { return "" }
	b:strings.Builder
	canonical(&b,value)
	return fmt.aprintf("templates-%s",digest(b.buf[:])[:16])
}

extract_directory :: proc(dir:string) -> (c.Catalog,string) {
	paths,err:=os.glob(fmt.aprintf("%s/*.html",dir))
	if err!=nil || len(paths)==0 { return {},fmt.aprintf("no HTML templates in %s",dir) }
	slice.sort(paths)
	levels:[dynamic]c.Level
	for path in paths {
		name:=os.base(path)
		if name=="SkillMarking.html" { continue }
		data,read_err:=os.read_entire_file(path,context.allocator)
		if read_err!=nil { return {},fmt.aprintf("%s: %v",path,read_err) }
		l,msg:=extract(name,data)
		if msg!="" { return {},msg }
		append(&levels,l)
	}
	v:=version(levels[:])
	if v=="" { return {},"cannot encode catalog" }
	return {schema_version=1,program_id="aquatics",version=v,levels=levels[:]},""
}

run :: proc(args:[]string) -> string {
	usage :: "usage: extract-curriculum [--output FILE] TEMPLATE_DIRECTORY"
	output:="curriculum.json"
	dir:string
	for i:=0;i<len(args);i+=1 {
		arg:=args[i]
		if arg=="--output" || arg=="-output" {
			i+=1
			if i>=len(args) { return usage }
			output=args[i]
		} else if strings.has_prefix(arg,"--output=") || strings.has_prefix(arg,"-output=") {
			output=arg[strings.index_byte(arg,'=')+1:]
		} else if dir!="" || strings.has_prefix(arg,"-") { return usage }
		else { dir=arg }
	}
	if dir=="" || output=="" { return usage }
	catalog,msg:=extract_directory(dir)
	if msg!="" { return msg }
	if err:=files.write_json(output,catalog); err!=nil { return fmt.aprintf("%s: %v",output,err) }
	fmt.printf("Extracted %d templates · %s\n",len(catalog.levels),catalog.version)
	return ""
}

main :: proc() {
	// All data and tokenizer scratch share the lifetime of this one-shot CLI.
	context.allocator=context.temp_allocator
	if msg:=run(os.args[1:]); msg!="" { fmt.eprintln(msg); os.exit(1) }
}
