package main

import "core:testing"
import "core:strings"

@(test)
arguments :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	defaults,_,err:=parse(nil)
	testing.expect(t,err=="" && strings.has_suffix(defaults.database,"/rec-tablet/lessons.sqlite3"))
	o,_,e:=parse({"--database","table.db","--share-server=https://test.invalid","--fullscreen","--smoke-test","--screenshot","screen.png"})
	testing.expect(t,e=="" && o.fullscreen && o.smoke_test && o.screenshot=="screen.png" && o.database=="table.db" && o.share_server=="https://test.invalid")
	for invalid in ([][]string{{"--screenshot","x.png"},{"--database"},{"--database","a","--smoke-test","--screenshot","./a"},{"--ui","legacy"},{"--unknown"}}) {
		_,_,problem:=parse(invalid)
		testing.expect(t,problem!="")
	}
	testing.expect(t,run({"adapt-rosters"})!="" && run({"extract-curriculum"})!="")
}
