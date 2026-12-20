package instance

import "core:fmt"
import "core:os"
import "core:testing"

@(test)
compatibility :: proc(t: ^testing.T) {
	dir, err := os.make_directory_temp("", "instance", context.allocator)
	if !testing.expect(t, err == nil) { return }
	defer delete(dir)
	defer os.remove_all(dir)
	path := fmt.aprintf("%s/db", dir)
	defer delete(path)
	invalid := fmt.aprintf("%s\x00suffix", path)
	defer delete(invalid)
	_, invalid_err := acquire(invalid)
	testing.expect(t, invalid_err == .IO && !os.exists(path))
	legacy := fmt.aprintf("%s.lock", path)
	defer delete(legacy)
	live := fmt.aprintf("%d\nRec Tablet\n", os.get_pid())
	defer delete(live)
	testing.expect(t, os.write_entire_file(legacy, live) == nil)
	_, busy := acquire(path)
	testing.expect(t, busy == .Legacy_App)
	testing.expect(t, os.write_entire_file(legacy, "2147483647\n") == nil)
	a, first := acquire(path)
	testing.expect(t, first == nil)
	_, second := acquire(path)
	testing.expect(t, second == .Already_Open)
	testing.expect(t, close(&a) == nil)
	b, third := acquire(path)
	testing.expect(t, third == nil)
	testing.expect(t, close(&b) == nil)
	testing.expect(t, os.exists(legacy))
}
