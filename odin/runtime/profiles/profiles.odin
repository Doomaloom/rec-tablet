package profiles

import "core:crypto/sha2"
import "core:encoding/base64"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "../../curriculum"
import "../../platform/files"
import "../../platform/instance"
import st "../../repository/store"
import repo "../../repository/transfer"
import wire "../../transfer"

// A snapshot belongs to its caller's operation arena. Serialize updates under
// the lifetime base lock. Never put a capability or a roster in this index.
Profile :: struct {
	instructor_id: string `json:"instructorId,omitempty"`,
	key: string,
	dataset: string `json:"datasetId"`,
	instructor, path: string,
}

Index :: struct {
	active: string,
	profiles: [dynamic]Profile,
	share_server: string `json:"shareServer,omitempty"`,
}

INVALID :: "Saved session index is invalid. Preserve the file and contact support."
IN_USE :: "Rec Tablet is already open for this instructor. Close the other window, then try again."

key :: proc(dataset,instructor:string) -> string {
	raw := strings.concatenate({dataset,"\x00",instructor})
	return base64.encode(transmute([]byte)raw,base64.ENC_URL_TABLE,options={.No_Padding})
}

identity :: proc(dataset,name,id:string) -> string {
	return key(dataset,fmt.aprintf("id:%s",id) if id!="" else name)
}

load :: proc(base:string) -> (Index,string) {
	data,e := os.read_entire_file(fmt.aprintf("%s.profiles.json",base),context.allocator)
	if e==.Not_Exist { return {},"" }
	if e!=nil { return {},"Cannot read saved session index." }
	index:Index
	if json.unmarshal(data,&index)!=nil { return {},INVALID }
	keys,paths: map[string]bool
	for p in index.profiles {
		if p.path=="" || strings.contains(p.path,"\x00") || p.key!=identity(p.dataset,p.instructor,p.instructor_id) ||
		   keys[p.key] || paths[p.path] { return {},INVALID }
		keys[p.key],paths[p.path]=true,true
	}
	return index,""
}

save :: proc(base:string,index:Index) -> string {
	if files.write_json(fmt.aprintf("%s.profiles.json",base),index)!=nil { return "Cannot save session index." }
	return ""
}

register :: proc(index:^Index,p:Profile,base:string,activate:=false) -> string {
	for old in index.profiles {
		if old.key==p.key && old.instructor_id!=p.instructor_id { return INVALID }
		if old.key==p.key && old.path!=p.path && p.path==base { return "" }
	}
	for &old in index.profiles {
		if old.path==p.path || old.key==p.key {
			if old==p && !activate { return "" }
			if old.key==index.active { index.active=p.key }
			old=p
			return save(base,index^)
		}
	}
	append(&index.profiles,p)
	return save(base,index^)
}

register_store :: proc(index:^Index,db:^st.Store) -> string {
	dataset,e := st.meta(db,"dataset_id")
	if e!="" { return e }
	name,err := st.meta(db,"instructor")
	if err!="" { return err }
	id,problem := repo.sync_instructor_id(db)
	if problem!="" { return problem }
	if strings.trim_space(dataset)=="" || strings.trim_space(name)=="" { return "" }
	return register(index,{id,identity(dataset,name,id),dataset,name,db.path},db.path)
}

digest :: proc(value:string) -> string {
	ctx: sha2.Context_256
	sum: [32]byte
	sha2.init_256(&ctx)
	sha2.update(&ctx,transmute([]byte)value)
	sha2.final(&ctx,sum[:])
	return string(hex.encode(sum[:]))
}

fresh :: proc(base:string,index:Index,k:string) -> string {
	seed := k
	for {
		path := fmt.aprintf("%s.sessions/%s.sqlite3",base,digest(seed))
		occupied := false
		for p in index.profiles {
			if p.path==path && p.key!=k { occupied=true; break }
		}
		if !occupied { return path }
		seed=fmt.aprintf("unbound:%s",seed)
	}
}

Database :: struct {
	store: st.Store,
	lock: instance.Lock,
}

release :: proc(db:^Database) -> string {
	if db.store.db!=nil && st.close(&db.store)!="" { return "Could not close the instructor database." }
	if instance.close(&db.lock)!=nil { return "Could not release the instructor database." }
	return ""
}

open :: proc(base,path:string,bundle:^curriculum.Bundle) -> (db:Database,err:string) {
	if path!=base {
		status:instance.Error
		db.lock,status=instance.acquire(path)
		if status!=nil { return {},IN_USE }
	}
	db.store,err=st.open(path,bundle)
	if err!="" { instance.close(&db.lock) }
	return
}

// Prefer canonical identity. Only a name-keyed, compatible roster may
// migrate in place. Lock even a brand new fallback before writing to it.
import_package :: proc(base:string,index:^Index,bundle:^curriculum.Bundle,p:wire.ClassPackage) -> (db:Database,recovered:bool,err:string) {
	id := ""
	if p.credentials!=nil {
		if p.sync==nil || p.sync.instructor_id=="" { return {},false,"Invalid sync identity." }
		id=p.sync.instructor_id
	}
	name,dataset := strings.trim_space(p.instructor),strings.trim_space(p.dataset_id)
	k := identity(dataset,name,id)
	path := ""
	legacy := false
	for row in index.profiles {
		if row.key==k {
			if row.instructor_id!=id { return {},false,INVALID }
			path,legacy=row.path,false
			break
		}
		if id!="" && row.instructor_id=="" && row.dataset==dataset && row.instructor==name {
			path,legacy=row.path,true
		}
	}
	if path=="" { path=fresh(base,index^,k) }
	else {
		_,status := os.stat(path,context.allocator)
		if status!=nil && status!=.Not_Exist { return {},false,"Cannot access saved classes." }
		recovered=status==.Not_Exist
	}
	defer if err!="" { release(&db) }
	for {
		if status := os.make_directory_all(os.dir(path),{.Read_User,.Write_User,.Execute_User}); status!=nil && status!=.Exist {
			return {},false,"Cannot create instructor directory."
		}
		db,err=open(base,path,bundle)
		if err!="" { return }
		old_id,e := repo.sync_instructor_id(&db.store)
		if e!="" { err=e; return }
		err=repo.validate_sync_profile(&db.store,p)
		if old_id!="" && old_id!=id { err="Saved profile belongs to another instructor." }
		if err=="" { break }
		if !legacy { return }
		if err=release(&db); err!="" { return }
		path,legacy=fresh(base,index^,k),false
	}
	_,err=repo.import_package(&db.store,p)
	if err!="" { return }
	index.active=k
	err=register(index,{id,k,dataset,name,path},base,true)
	return
}
