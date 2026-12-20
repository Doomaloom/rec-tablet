package files

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

@(test)
snapshot :: proc(t: ^testing.T) {
	dir, err := os.make_directory_temp("", "snapshot", context.allocator)
	if !testing.expect(t, err == nil) { return }
	defer delete(dir)
	defer os.remove_all(dir)
	path := fmt.aprintf("%s/data", dir)
	defer delete(path)
	alias := fmt.aprintf("%s/link", dir)
	defer delete(alias)
	testing.expect(t, same_path("sub/../missing", "./missing"))
	testing.expect(t, os.write_entire_file(path, "old") == nil)
	invalid := fmt.aprintf("%s\x00suffix", path)
	defer delete(invalid)
	testing.expect(t, write_atomic(invalid, nil) == .Invalid_Path)
	original, old_err := os.read_entire_file(path, context.allocator)
	defer delete(original)
	testing.expect(t, old_err == nil && string(original) == "old")
	testing.expect(t, os.link(path, alias) == nil)
	testing.expect(t, same_path(path, alias))
	Record :: struct { name: string }
	testing.expect(t, write_json(path, Record{"<a&b>"}) == nil)
	testing.expect(t, !same_path(path, alias))
	data, read_err := os.read_entire_file(path, context.allocator)
	defer delete(data)
	testing.expect(t, read_err == nil && strings.contains(string(data), "<a&b>") && strings.has_suffix(string(data), "\n"))
	info, stat_err := os.stat(path, context.allocator)
	if !testing.expect(t, stat_err == nil) { return }
	defer os.file_info_delete(info, context.allocator)
	testing.expect(t, info.mode == {.Read_User, .Write_User})
	testing.expect(t, write_atomic(dir, data) != nil)
}
