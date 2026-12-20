package lessonplan

import "core:fmt"
import "core:strings"
import "core:testing"
import "core:time"
import "core:unicode/utf8"
import "../../platform/fonts"
import "../../platform/gles"

@(test)
long_activity :: proc(t: ^testing.T) {
	context.allocator=context.temp_allocator
	r:=new(gles.Renderer)
	f:=new(fonts.Cache)
	if err:=fonts.init(f,r); err!="" { testing.expect(t,false,err); return }
	defer fonts.destroy(f)
	value:=strings.repeat("é水",2000)
	v:=View{details={0,0,584,260}}
	append(&v.sections,Section{value,false})
	begin:=time.tick_now()
	measure_details(&v,f)
	cold:=time.tick_since(begin)
	bytes:=0
	for line in v.lines {
		testing.expect(t,utf8.valid_string(line.value) && len(line.value)>0)
		testing.expect(t,fonts.measure(f,line.value,20)<=560)
		bytes+=len(line.value)
	}
	testing.expect(t,bytes==10000 && v.max_scroll>0)
	shapes:=f.shapes
	begin=time.tick_now()
	for i in 0..<200 {
		v.scroll=v.max_scroll*f32(i)/199
		measure_details(&v,f)
		visible:=visible_lines(&v)
		testing.expect(t,len(visible)>0 && len(visible)<=12)
	}
	testing.expect(t,f.shapes==shapes)
	fmt.printf("10 kB UTF-8: %d lines, initial wrap %v, 200 viewport lookups %v\n",len(v.lines),cold,time.tick_since(begin))
	part,rest:=next_line(f,"  one two\nthree",560,false)
	testing.expect(t,part=="one two" && rest=="three")
}
