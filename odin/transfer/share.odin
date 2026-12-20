package transfer

import "core:strings"
import "../platform/curl"

DEFAULT_SHARE_SERVER :: "https://decksupervisor.fly.dev"
CODE_NOT_RECOGNISED :: "Code not recognised, or sharing has ended. Ask the deck supervisor for a new code."
TOO_MANY_TRIES :: "Too many tries. Wait a minute, then try again."
NO_CONNECTION :: "Cannot reach the server. Check the Wi-Fi connection, then try again."
SHARE_FAILED :: "Could not load your classes. Try again, or ask the deck supervisor for help."

redeem_error :: proc(status:int) -> string {
	switch status {
	case 403,404,410: return CODE_NOT_RECOGNISED
	case 429: return TOO_MANY_TRIES
	}
	return SHARE_FAILED
}

decode_shared_package :: proc(data:[]byte, server:string) -> (ClassPackage,string) {
	if len(data)>curl.REDEEM_LIMIT { return {},"shared class package is too large" }
	wrapper:struct { payload:Raw_JSON `json:"package"`, sync:Raw_JSON }
	if !decode(string(data),&wrapper) || wrapper.payload=="" { return {},SHARE_FAILED }
	p,err:=decode_package(transmute([]byte)wrapper.payload)
	if err!="" { return {},err }
	if wrapper.sync!="" && wrapper.sync!="null" {
		c:=new(SyncCredentials)
		if !decode(string(wrapper.sync),c) { return {},SHARE_FAILED }
		if p.sync==nil || c.schema_version!=1 || p.sync.schema_version!=1 || c.session_id!=p.sync.session_id ||
		   c.dataset_id!=p.dataset_id || c.dataset_id!=p.sync.dataset_id || c.instructor_id!=p.sync.instructor_id ||
		   c.upload_token=="" || c.read_token=="" {
			return {},"invalid results sync credentials"
		}
		c.server=strings.clone(server)
		p.credentials=c
	}
	return p,""
}

fetch_shared_package :: proc(server,code:string,cancel:^bool=nil) -> (ClassPackage,string) {
	url:=strings.trim_right(strings.trim_space(server),"/")
	if url=="" { url=DEFAULT_SHARE_SERVER }
	bad_code :: "enter a six digit instructor code"
	if len(code)!=6 { return {},bad_code }
	for digit in code { if digit<'0' || digit>'9' { return {},bad_code } }
	body:=strings.concatenate({`{"code":"`,code,`"}`})
	defer delete(body)
	response,err:=curl.perform({server=url,endpoint=.Redeem,body=body,cancel=cancel})
	#partial switch err {
	case .None:
		defer delete(response.body)
		return decode_shared_package(response.body[:],url)
	case .HTTP_Status: return {},redeem_error(response.status)
	case .Too_Large: return {},"shared class package is too large"
	case .Invalid_Request:
		if strings.has_prefix(url,"http://") && !strings.contains_any(url,"@?#") {
			return {},"share servers must use HTTPS except for localhost development"
		}
		return {},"share server must be a valid HTTPS URL"
	case: return {},NO_CONNECTION
	}
}
