package adapt_rosters

import "core:fmt"
import "core:os"
import "core:strings"
import "../../transfer"
import "../../platform/files"

run :: proc(args:[]string) -> string {
	usage :: "usage: rec-tablet adapt-rosters --dataset-id ID --instructor NAME INPUT.json OUTPUT.json"
	dataset,instructor:string
	i:=0
	for i<len(args) && strings.has_prefix(args[i],"-") && args[i]!="-" {
		arg:=args[i]
		i+=1
		if arg=="--" { break }
		key:=strings.trim_prefix(strings.trim_prefix(arg,"-"),"-")
		value:string
		if pos:=strings.index_byte(key,61); pos>=0 { key,value=key[:pos],key[pos+1:] } else {
			if i>=len(args) { return usage }
			value=args[i]
			i+=1
		}
		switch key {
		case "dataset-id": dataset=value
		case "instructor": instructor=value
		case: return usage
		}
	}
	if len(args)-i!=2 || instructor=="" || dataset=="" { return usage }
	data,err:=os.read_entire_file(args[i],context.allocator)
	if err!=nil { return fmt.aprintf("%s: %v",args[i],err) }
	p,msg:=transfer.adapt(data,dataset,instructor)
	if msg!="" { return msg }
	if e:=files.write_json(args[i+1],p); e!=nil { return fmt.aprintf("%s: %v",args[i+1],e) }
	return ""
}

main :: proc() {
	context.allocator=context.temp_allocator
	if msg:=run(os.args[1:]); msg!="" { fmt.eprintln(msg); os.exit(1) }
}
