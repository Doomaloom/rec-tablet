package main

import "core:fmt"
import "core:os"
import "core:strings"
import "../../runtime/host"
import "../../transfer"
import "../../platform/files"
import adapt "../adapt_rosters"
import extract "../extract_curriculum"

Usage :: `Usage: rec-tablet [--database FILE] [--share-server URL] [--fullscreen]
                  [--smoke-test [--screenshot FILE.png]]
       rec-tablet adapt-rosters --dataset-id ID --instructor NAME INPUT.json OUTPUT.json
       rec-tablet extract-curriculum [--output FILE] TEMPLATE_DIRECTORY`

parse :: proc(args: []string) -> (options: host.Options,help: bool,err: string) {
	options.share_server = os.get_env("REC_TABLET_SHARE_SERVER",context.allocator)
	if options.share_server=="" { options.share_server=transfer.DEFAULT_SHARE_SERVER }
	for i:=0; i<len(args); i+=1 {
		arg := args[i]
		if !strings.has_prefix(arg,"-") { return {},false,Usage }
		key := strings.trim_prefix(strings.trim_prefix(arg,"-"),"-")
		value: string
		pos := strings.index_byte(key,'=')
		if pos>=0 { key,value = key[:pos],key[pos+1:] }
		switch key {
		case "help","h": return {},true,""
		case "fullscreen","smoke-test":
			if pos>=0 && value!="true" && value!="false" { return {},false,Usage }
			if key=="fullscreen" { options.fullscreen=value!="false" }
			else { options.smoke_test=value!="false" }
		case "database","share-server","screenshot","ui":
			if pos<0 {
				i+=1
				if i>=len(args) { return {},false,Usage }
				value=args[i]
			}
			switch key {
			case "database":
				if value=="" { return {},false,"Expected database path" }
				options.database=value
			case "share-server": options.share_server=value
			case "screenshot": options.screenshot=value
			case "ui": if value!="next" { return {},false,"Only the large next UI is available" }
			}
		case: return {},false,Usage
		}
	}
	if options.database=="" {
		data := os.get_env("XDG_DATA_HOME",context.allocator)
		if data=="" {
			home,status := os.user_home_dir(context.allocator)
			if status!=nil || home=="" { return {},false,"Home directory unavailable" }
			data=fmt.aprintf("%s/.local/share",home)
		}
		options.database=fmt.aprintf("%s/rec-tablet/lessons.sqlite3",strings.trim_right(data,"/"))
	}
	if options.screenshot!="" {
		if !options.smoke_test { return {},false,"--screenshot requires --smoke-test" }
		if files.same_path(options.screenshot,options.database) { return {},false,"Screenshot would overwrite the database" }
	}
	return
}

run :: proc(args: []string) -> string {
	if len(args)>0 {
		switch args[0] {
		case "adapt-rosters": return adapt.run(args[1:])
		case "extract-curriculum": return extract.run(args[1:])
		}
	}
	options,help,err := parse(args)
	if help { fmt.println(Usage); return "" }
	if err!="" { return err }
	return host.run(options)
}

main :: proc() {
	context.allocator=context.temp_allocator
	if err:=run(os.args[1:]); err!="" { fmt.eprintln("Rec Tablet:",err); os.exit(1) }
}
