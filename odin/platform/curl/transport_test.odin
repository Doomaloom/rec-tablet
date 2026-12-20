package curl

import "core:fmt"
import "core:net"
import "core:strings"
import "core:sys/linux"
import "core:testing"
import "core:thread"
import lib "vendor:curl"

@(test)
policy :: proc(t: ^testing.T) {
	u := lib.url()
	defer lib.url_cleanup(u)
	for server in ([]string{"http://localhost", "http://127.0.0.2:8080", "http://[::1]", "https://example.invalid/prefix/"}) {
		testing.expectf(t, parse_url(u, server, "/a"), "%s", server)
		testing.expectf(t, valid_server(server), "%s", server)
	}
	for server in ([]string{"http://127.0.0.1.invalid", "http://localhost.example", "http://remote", "https://user@host", "file:///tmp", "https://host?q", "https://host#frag", "https://host\x00", "https:///host"}) {
		testing.expectf(t, !parse_url(u, server, "/a"), "%s", server)
		testing.expectf(t, !valid_server(server), "%s", server)
	}
	_, bad := perform({server = "https://example.invalid", endpoint = .Read, token = "x\r\ny"})
	testing.expect(t, bad == .Invalid_Request)
	cancel := true
	_, err := perform({cancel = &cancel})
	testing.expect(t, err == .Cancelled && progress(&cancel, 0, 0, 0, 0) != 0)
	sink := Sink{ctx = context, limit = 4}
	defer delete(sink.body)
	bytes := [2]byte{'a','b'}
	testing.expect(t, receive(&bytes[0], 1, 2, &sink) == 2)
	testing.expect(t, receive(&bytes[0], 1, 2, &sink) == 2)
	testing.expect(t, receive(&bytes[0], 1, 1, &sink) == 0 && sink.err == .Too_Large)
}

@(private)
Fixture :: struct {
	socket: net.TCP_Socket,
	reply: string,
	wire: [2048]byte,
	n: int,
}

@(private)
answer :: proc(f: ^Fixture) {
	fds := [1]linux.Poll_Fd{{fd = linux.Fd(f.socket), events = {.IN}}}
	if n, _ := linux.poll(fds[:], 1500); n != 1 { return }
	client, _, err := net.accept_tcp(f.socket)
	if err != nil { return }
	defer net.close(client)
	for f.n < len(f.wire) {
		n, e := net.recv_tcp(client, f.wire[f.n:])
		if e != nil || n == 0 { return }
		f.n += n
		s := string(f.wire[:f.n])
		if strings.contains(s, "\r\n\r\n") && (strings.has_prefix(s, "GET") || strings.has_suffix(s, "{}")) { break }
	}
	net.send_tcp(client, transmute([]byte)f.reply)
}

@(test)
local_transport :: proc(t: ^testing.T) {
	for endpoint in Endpoint {
		sock, err := net.listen_tcp({address = net.IP4_Loopback})
		if !testing.expect(t, err == nil) { return }
		defer net.close(sock)
		bound, _ := net.bound_endpoint(sock)
		server := fmt.aprintf("http://127.0.0.1:%d", bound.port)
		defer delete(server)
		f := Fixture{socket = sock, reply = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}"}
		if endpoint == .Upload { f.reply = "HTTP/1.1 302 Found\r\nLocation: /other\r\nContent-Length: 0\r\n\r\n" }
		worker := thread.create_and_start_with_poly_data(&f, answer)
		response, result := perform({
			server = server, endpoint = endpoint, timeout_ms = 1200,
			token = "" if endpoint == .Redeem else "fixture",
			body = "" if endpoint == .Read else "{}",
		})
		defer delete(response.body)
		thread.join(worker)
		thread.destroy(worker)
		if endpoint == .Upload {
			testing.expect(t, result == .HTTP_Status && response.status == 302)
		} else {
			testing.expectf(t, result == nil && string(response.body[:]) == "{}", "%v", result)
		}
		wire := string(f.wire[:f.n])
		prefix := [Endpoint]string{.Redeem = "POST /api/device-shares/redeem ", .Read = "GET /api/device-results ", .Upload = "POST /api/device-results/upload "}
		testing.expect(t, strings.has_prefix(wire, prefix[endpoint]))
		testing.expect(t, strings.contains(wire, "Content-Type: application/json"))
		testing.expect(t, strings.contains(wire, "Authorization: Bearer fixture") == (endpoint != .Redeem))
	}
}
