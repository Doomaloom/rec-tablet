package repository_sync

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:sync"
import "../../platform/curl"
import wire "../../transfer"
import st "../store"
import repo "../transfer"

@(private)
network: sync.Mutex

Transport :: proc(req: curl.Request) -> (curl.Response,curl.Error)

@(private)
request :: proc(perform: Transport,req: curl.Request,response: ^$T) -> string {
	reply,status := perform(req)
	defer delete(reply.body)
	#partial switch status {
	case .None:
	case .Cancelled: return "results sync cancelled"
	case .Too_Large: return "results response too large"
	case .HTTP_Status: return fmt.aprintf("results server returned %d",reply.status)
	case: return "cannot reach results server"
	}
	if len(reply.body)>curl.SYNC_LIMIT { return "results response too large" }
	if strings.contains(string(reply.body[:]),"\x00") || json.unmarshal(reply.body[:],response,.JSON,flags={.Disallow_Integer_Wrap})!=nil {
		return "invalid results response"
	}
	return ""
}

sync_status :: proc(s: ^st.Store) -> (pending,review: int,err: string) {
	r,e := st.one(s,"SELECT (SELECT COUNT(*) FROM sync_outbox) pending,(SELECT COUNT(*) FROM sync_review) review")
	return st.num(r,"pending"),st.num(r,"review"),e
}

Sent :: struct {
	operation_id, record_id, body: string,
}

Receipt :: struct {
	operation_id: string `json:"operationId"`,
	status: string,
	revision: wire.JSON_Integer,
}

Upload_Response :: struct {
	schema_version: wire.JSON_Integer `json:"schemaVersion"`,
	receipts: []Receipt,
}

// Transport transactions do not call store.commit, which derives new local
// operations. Commit a frozen batch to disk before starting any network I/O.
@(private)
freeze :: proc(s: ^st.Store,rejected: map[string]bool) -> (batch: []Sent,err: string) {
	if err = st.begin(s); err!="" { return nil,err }
	defer if err!="" { st.rollback(s) }
	excluded,status := json.marshal(rejected)
	if status!=nil { return nil,"cannot encode rejected operations" }
	rows,e := st.rows(s,`SELECT o.* FROM sync_outbox o
		WHERE o.seq=(SELECT MIN(n.seq) FROM sync_outbox n WHERE n.record_id=o.record_id)
		AND NOT EXISTS(SELECT 1 FROM sync_review r WHERE r.record_id=o.record_id)
		AND o.operation_id NOT IN(SELECT key FROM json_each(?)) ORDER BY seq LIMIT 200`,string(excluded))
	if e!="" { return nil,e }
	batch = make([]Sent,len(rows))
	for r,i in rows {
		op := Sent{st.str(r,"operation_id"),st.str(r,"record_id"),st.str(r,"body")}
		if st.num(r,"frozen")==0 {
			state,read_err := st.one(s,"SELECT revision FROM sync_state WHERE record_id=?",op.record_id)
			if read_err!="" { return nil,read_err }
			frozen,update_err := st.one(s,`UPDATE sync_outbox SET body=json_set(body,'$.baseRevision',?),frozen=1
				WHERE operation_id=? RETURNING body`,st.num(state,"revision"),op.operation_id)
			if update_err!="" { return nil,update_err }
			op.body = st.str(frozen,"body")
		}
		variant: struct { operationId,recordId: string }
		if json.unmarshal(transmute([]byte)op.body,&variant)!=nil ||
		   variant.operationId!=op.operation_id || variant.recordId!=op.record_id {
			return nil,"invalid queued operation"
		}
		batch[i] = op
	}
	return batch,st.exec(s,"COMMIT")
}

@(private)
acknowledge :: proc(s: ^st.Store,batch: []Sent,receipts: []Receipt,rejected: ^map[string]bool) -> (err: string) {
	if err = st.begin(s); err!="" { return err }
	defer if err!="" { st.rollback(s) }
	sent: map[string]Sent
	for op in batch { sent[op.operation_id] = op }
	progress := false
	for r in receipts {
		op,ok := sent[r.operation_id]
		if !ok { continue }
		progress = true
		switch r.status {
		case "accepted","already_accepted":
			if r.revision<1 { return "invalid receipt revision" }
			err = st.exec(s,"UPDATE sync_state SET revision=? WHERE record_id=?",int(r.revision),op.record_id)
		case "pending_review":
			err = st.exec(s,"INSERT OR REPLACE INTO sync_review VALUES(?,?,?,?)",op.operation_id,op.record_id,r.status,op.body)
		case "rejected":
			if op.operation_id not_in rejected^ {
				rejected^[strings.clone(op.operation_id,rejected^.allocator)] = true
			}
			continue
		case: return "unknown receipt status"
		}
		if err!="" { return err }
		if err = st.exec(s,"DELETE FROM sync_outbox WHERE operation_id=?",op.operation_id); err!="" { return err }
	}
	if !progress { return "no acknowledged results; queue retained" }
	return st.exec(s,"COMMIT")
}

upload_pending :: proc(s: ^st.Store,cancel: ^bool=nil,perform: Transport=curl.perform) -> string {
	sync.mutex_guard(&network)
	g,err := repo.grant(s)
	if err==st.NOT_FOUND { return "" }
	if err!="" { return err }
	// Only the grant and rejected IDs span batches. Run freeze through
	// acknowledgement in one arena so receipts can borrow the frozen rows.
	outer := context.allocator
	rejected := make(map[string]bool,outer)
	scratch: virtual.Arena
	if virtual.arena_init_growing(&scratch,1<<20)!=nil { return "cannot allocate upload memory" }
	defer virtual.arena_destroy(&scratch)
	for cancel==nil || !sync.atomic_load(cancel) {
		context.allocator = virtual.arena_allocator(&scratch)
		context.temp_allocator = context.allocator
		defer virtual.arena_free_all(&scratch)
		batch,e := freeze(s,rejected)
		if e!="" { return strings.clone(e,outer) }
		if len(batch)==0 {
			if len(rejected)>0 { return "results server rejected some results; queue retained" }
			return ""
		}
		operations := make([]wire.Raw_JSON,len(batch))
		for op,i in batch { operations[i] = wire.Raw_JSON(op.body) }
		msg := struct { schemaVersion: int, operations: []wire.Raw_JSON }{1,operations}
		body,status := json.marshal(msg)
		if status!=nil { return "cannot encode results" }
		reply: Upload_Response
		err = request(perform,{server=g.server,endpoint=.Upload,body=string(body),token=g.upload_token,cancel=cancel},&reply)
		if err!="" { return strings.clone(err,outer) }
		if reply.schema_version!=1 { return "unsupported sync response" }
		if err = acknowledge(s,batch,reply.receipts,&rejected); err!="" { return strings.clone(err,outer) }
	}
	return "results sync cancelled"
}
