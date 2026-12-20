package curl

import "base:runtime"
import "core:c"
import "core:fmt"
import "core:net"
import "core:strings"
import "core:sync"
import lib "vendor:curl"

Endpoint :: enum { Redeem, Upload, Read }
Request :: struct {
	server: string,
	endpoint: Endpoint,
	body: string,
	token: string,
	timeout_ms: int, // zero uses 25 seconds
	cancel: ^bool,   // optional, set with sync.atomic_store
}

Response :: struct {
	status: int,
	body: [dynamic]byte,
}

Error :: enum { None, Invalid_Request, Setup, Network, Cancelled, Timeout, Too_Large, HTTP_Status, Allocation }
REDEEM_LIMIT :: 10 * 1024 * 1024 + 2048
SYNC_LIMIT :: 16 * 1024 * 1024

@(private)
ready: bool

@(init, private)
initialize :: proc "contextless" () { ready = lib.global_init(lib.GLOBAL_DEFAULT) == .E_OK }

@(fini, private)
shutdown :: proc "contextless" () { if ready { lib.global_cleanup() } }

@(private)
Sink :: struct {
	ctx: runtime.Context,
	body: [dynamic]byte,
	limit: int,
	err: Error,
}

@(private)
receive :: proc "c" (buffer: [^]byte, size, count: c.size_t, data: rawptr) -> c.size_t {
	s := (^Sink)(data)
	context = s.ctx
	if size == 0 || count == 0 { return 0 }
	if count > c.size_t(s.limit-len(s.body))/size {
		s.err = .Too_Large
		return 0
	}
	n := size * count
	if _, err := append(&s.body, ..buffer[:n]); err != nil {
		s.err = .Allocation
		return 0
	}
	return n
}

@(private)
progress :: proc "c" (data: rawptr, total, received, sending, sent: i64) -> c.int {
	if data != nil && sync.atomic_load((^bool)(data)) { return 1 }
	return 0
}

// Pass the same parsed URL to libcurl that was checked here.
@(private)
parse_url :: proc(url: ^lib.CURLU, server, path: string) -> bool {
	base := strings.trim_right(strings.trim_space(server), "/")
	if strings.contains_any(base, "\x00?#\\") { return false }
	secure := strings.has_prefix(base, "https://")
	if !secure && !strings.has_prefix(base, "http://") { return false }
	authority := base[8 if secure else 7:]
	if authority == "" || authority[0] == '/' { return false }
	full := fmt.caprintf("%s%s", base, path)
	defer delete(full)
	if lib.url_set(url, .URL, full, {.DISALLOW_USER}) != .E_OK { return false }
	host: cstring
	if lib.url_get(url, .HOST, &host, {}) != .E_OK { return false }
	defer lib.free(rawptr(host))
	name := string(host)
	if secure { return len(name) > 0 }
	if strings.equal_fold(name, "localhost") || name == "[::1]" { return true }
	addr, ok := net.parse_ip4_address(name)
	return ok && addr[0] == 127 && strings.has_prefix(name, "127.")
}

// Synchronous. Inputs remain borrowed until return. On success delete(response.body).
// Failures retain only the HTTP status, never a server error page or credentials.
perform :: proc(req: Request) -> (Response, Error) {
	if !ready { return {}, .Setup }
	if req.cancel != nil && sync.atomic_load(req.cancel) { return {}, .Cancelled }
	if req.timeout_ms < 0 || (req.endpoint == .Redeem) != (req.token == "") ||
	   (req.endpoint == .Read) != (req.body == "") { return {}, .Invalid_Request }
	for ch in req.token {
		if ch <= ' ' || ch == 127 { return {}, .Invalid_Request }
	}
	paths := [Endpoint]string{.Redeem = "/api/device-shares/redeem", .Read = "/api/device-results", .Upload = "/api/device-results/upload"}
	url := lib.url()
	if url == nil { return {}, .Setup }
	defer lib.url_cleanup(url)
	if !parse_url(url, req.server, paths[req.endpoint]) { return {}, .Invalid_Request }
	headers := lib.slist_append(nil, "Content-Type: application/json")
	if headers == nil { return {}, .Setup }
	defer lib.slist_free_all(headers)
	if req.token != "" {
		header := fmt.caprintf("Authorization: Bearer %s", req.token)
		defer delete(header)
		if lib.slist_append(headers, header) == nil { return {}, .Setup }
	}
	sink := Sink{ctx = context, limit = REDEEM_LIMIT if req.endpoint == .Redeem else SYNC_LIMIT}
	defer delete(sink.body)
	h := lib.easy_init()
	if h == nil { return {}, .Setup }
	defer lib.easy_cleanup(h)
	timeout := c.long(req.timeout_ms if req.timeout_ms > 0 else 25_000)
	if lib.easy_setopt(h, .CURLU, url) != .E_OK ||
	   lib.easy_setopt(h, .PROTOCOLS_STR, cstring("https,http")) != .E_OK ||
	   lib.easy_setopt(h, .NOPROXY, cstring("*")) != .E_OK ||
	   lib.easy_setopt(h, .SSL_VERIFYPEER, c.long(1)) != .E_OK ||
	   lib.easy_setopt(h, .SSL_VERIFYHOST, c.long(2)) != .E_OK ||
	   lib.easy_setopt(h, .FOLLOWLOCATION, c.long(0)) != .E_OK ||
	   lib.easy_setopt(h, .NOSIGNAL, c.long(1)) != .E_OK ||
	   lib.easy_setopt(h, .TIMEOUT_MS, timeout) != .E_OK ||
	   lib.easy_setopt(h, .HTTPHEADER, headers) != .E_OK ||
	   lib.easy_setopt(h, .WRITEFUNCTION, receive) != .E_OK ||
	   lib.easy_setopt(h, .WRITEDATA, &sink) != .E_OK ||
	   lib.easy_setopt(h, .NOPROGRESS, c.long(0)) != .E_OK ||
	   lib.easy_setopt(h, .XFERINFOFUNCTION, progress) != .E_OK ||
	   lib.easy_setopt(h, .XFERINFODATA, req.cancel) != .E_OK { return {}, .Setup }
	if req.endpoint != .Read {
		if lib.easy_setopt(h, .POSTFIELDSIZE_LARGE, i64(len(req.body))) != .E_OK ||
		   lib.easy_setopt(h, .POSTFIELDS, raw_data(req.body)) != .E_OK { return {}, .Setup }
	}
	result := lib.easy_perform(h)
	if sink.err != nil { return {}, sink.err }
	if result == .E_ABORTED_BY_CALLBACK { return {}, .Cancelled }
	if result == .E_OPERATION_TIMEDOUT { return {}, .Timeout }
	status: c.long
	if result != .E_OK || lib.easy_getinfo(h, .RESPONSE_CODE, &status) != .E_OK { return {}, .Network }
	if status != 200 { return {status = int(status)}, .HTTP_Status }
	body := sink.body
	sink.body = nil
	return {int(status), body}, nil
}

// Check settings using the transport parser without issuing a request.
valid_server :: proc(value: string) -> bool {
	if !ready { return false }
	url := lib.url()
	if url == nil { return false }
	defer lib.url_cleanup(url)
	return parse_url(url,value,"/api/device-shares/redeem")
}
