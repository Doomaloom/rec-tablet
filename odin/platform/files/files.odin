package files

import "core:encoding/json"
import "core:fmt"
import "core:math/rand"
import "core:os"
import "core:strings"

@(private)
absolute :: proc(path, cwd: string) -> (string, bool) {
	if os.is_absolute_path(path) {
		result, err := os.clean_path(path, context.allocator)
		return result, err == nil
	}
	result, err := os.join_path({cwd, path}, context.allocator)
	return result, err == nil
}

// Compare normalized names even before creation, then check existing aliases.
same_path :: proc(a, b: string) -> bool {
	if a == b { return true }
	cwd, err := os.get_working_directory(context.allocator)
	if err == nil {
		defer delete(cwd)
		x, ax := absolute(a, cwd)
		defer delete(x)
		y, by := absolute(b, cwd)
		defer delete(y)
		if ax && by && x == y { return true }
	}
	left, le := os.stat(a, context.allocator)
	if le != nil { return false }
	defer os.file_info_delete(left, context.allocator)
	right, re := os.stat(b, context.allocator)
	if re != nil { return false }
	defer os.file_info_delete(right, context.allocator)
	return left.device == right.device && left.inode == right.inode
}

// Create privately from the first open, even with a permissive umask.
write_atomic :: proc(path: string, data: []byte) -> os.Error {
	if strings.contains(path, "\x00") { return .Invalid_Path }
	dir := os.dir(path)
	if dir == "" { dir = "." }
	for _ in 0..<32 {
		tmp := fmt.aprintf("%s/.rec-tablet-%x.tmp", dir, rand.uint64())
		defer delete(tmp)
		f, err := os.open(tmp, {.Write, .Create, .Excl}, {.Read_User, .Write_User})
		if err == .Exist { continue }
		if err != nil { return err }
		renamed := false
		defer if !renamed { os.remove(tmp) }
		n, write_err := os.write(f, data)
		if write_err == nil && n != len(data) { write_err = .Short_Write }
		if write_err == nil { write_err = os.sync(f) }
		close_err := os.close(f)
		if write_err != nil { return write_err }
		if close_err != nil { return close_err }
		os.rename(tmp, path) or_return
		renamed = true
		return nil
	}
	return .Exist
}

JSON_Error :: union #shared_nil { json.Marshal_Error, os.Error }

write_json :: proc(path: string, value: any) -> JSON_Error {
	b := strings.builder_make(context.allocator)
	defer strings.builder_destroy(&b)
	err := json.marshal_to_builder(&b, value, {pretty = true, use_spaces = true, spaces = 2})
	if err != nil { return err }
	_, alloc_err := strings.write_byte(&b, '\n')
	if alloc_err != nil { return json.Marshal_Error(alloc_err) }
	io_err := write_atomic(path, b.buf[:])
	if io_err != nil { return io_err }
	return nil
}
