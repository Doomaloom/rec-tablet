package sessionsharing

import "core:strings"
import "../../../platform/curl"

save :: proc(value: string,owner: rawptr,callback: proc(rawptr,string) -> string) -> string {
	server := strings.trim_right(strings.trim_space(value),"/")
	if !curl.valid_server(server) { return "Enter an HTTPS server URL. HTTP is allowed only for localhost." }
	if callback==nil { return "Server settings are unavailable." }
	return callback(owner,server)
}
