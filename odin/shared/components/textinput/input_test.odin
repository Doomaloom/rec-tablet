package textinput
import "core:testing"

@(test)
edit_unicode :: proc(t: ^testing.T) {
	i: Input
	edit(&i,.Backspace)
	testing.expect(t,insert(&i,"aéz"))
	edit(&i,.Left)
	edit(&i,.Backspace)
	testing.expect(t,value(&i) == "az")
	testing.expect(t,insert(&i,"ü") && value(&i) == "aüz")
	edit(&i,.Delete)
	testing.expect(t,value(&i) == "aü" && !insert(&i,"\n"))
}
