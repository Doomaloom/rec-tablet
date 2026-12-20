package instance

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/posix"

// core:sys/posix exposes the fcntl struct, but lacks the BSD flock call.
// Linux and Darwin share these sys/file.h flags.
foreign import libc "system:c"
@(private)
foreign libc {
	flock :: proc(fd: posix.FD, operation: i32) -> posix.result ---
}
@(private)
LOCK_EX :: 2
@(private)
LOCK_NB :: 4
@(private)
LOCK_UN :: 8

Lock :: struct { file: ^os.File }
Error :: enum { None, Legacy_App, Already_Open, IO }

@(private)
legacy_running :: proc(database: string) -> bool {
	path := fmt.aprintf("%s.lock", database)
	defer delete(path)
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false }
	defer delete(data)
	input := string(data)
	line, _ := strings.split_by_byte_iterator(&input, '\n')
	if strings.has_prefix(line, "+") { line = line[1:] }
	for ch in line {
		if ch < '0' || ch > '9' { return false }
	}
	pid, ok := strconv.parse_int(line, 10)
	if !ok || pid <= 0 || pid > int(max(i32)) { return false }
	status := posix.kill(posix.pid_t(pid), {})
	return status == .OK || posix.errno() == .EPERM
}

// Hold the same inode as the Go application until close. Never unlink it.
acquire :: proc(database: string) -> (Lock, Error) {
	if strings.contains(database, "\x00") { return {}, .IO }
	if legacy_running(database) { return {}, .Legacy_App }
	path := fmt.aprintf("%s.go.lock", database)
	defer delete(path)
	file, err := os.open(path, {.Read, .Write, .Create}, {.Read_User, .Write_User})
	if err != nil { return {}, .IO }
	status := flock(posix.FD(os.fd(file)), LOCK_EX | LOCK_NB)
	if status != .OK {
		busy := posix.errno() == .EWOULDBLOCK
		os.close(file)
		return {}, .Already_Open if busy else .IO
	}
	return {file}, nil
}

close :: proc(lock: ^Lock) -> Error {
	if lock.file == nil { return nil }
	status := flock(posix.FD(os.fd(lock.file)), LOCK_UN)
	err := os.close(lock.file)
	lock.file = nil
	if status != .OK || err != nil { return .IO }
	return nil
}
