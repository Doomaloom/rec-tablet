package instance

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/linux"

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
	status := linux.kill(linux.Pid(pid), {})
	return status == nil || status == .EPERM
}

// Hold the same inode as the Go application until close. Never unlink it.
acquire :: proc(database: string) -> (Lock, Error) {
	if strings.contains(database, "\x00") { return {}, .IO }
	if legacy_running(database) { return {}, .Legacy_App }
	path := fmt.aprintf("%s.go.lock", database)
	defer delete(path)
	file, err := os.open(path, {.Read, .Write, .Create}, {.Read_User, .Write_User})
	if err != nil { return {}, .IO }
	status := linux.flock(linux.Fd(os.fd(file)), {.EX, .NB})
	if status != nil {
		os.close(file)
		return {}, .Already_Open if status == .EAGAIN else .IO
	}
	return {file}, nil
}

close :: proc(lock: ^Lock) -> Error {
	if lock.file == nil { return nil }
	status := linux.flock(linux.Fd(os.fd(lock.file)), {.UN})
	err := os.close(lock.file)
	lock.file = nil
	if status != nil || err != nil { return .IO }
	return nil
}
