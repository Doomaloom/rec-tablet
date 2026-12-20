package curriculum

import "core:testing"
import "core:strings"
import "core:encoding/json"
import "core:encoding/hex"
import "core:crypto/sha2"

digest :: proc(data: []byte) -> string {
	ctx: sha2.Context_256
	sum: [32]byte
	sha2.init_256(&ctx)
	sha2.update(&ctx,data)
	sha2.final(&ctx,sum[:])
	return string(hex.encode(sum[:]))
}

@(test)
report_cards :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b: Bundle
	if !testing.expect(t,init(&b)) { return }
	c := &b.current
	testing.expect(t,len(c.levels)==23 && len(c.by_skill)==363)
	testing.expect(t,catalog_for(&b,b.migration.from)==&b.previous && catalog_for(&b,"unknown")==nil)
	testing.expect(t,normalize_level(c,"sPLAsh 2-a")=="Splash2A" && normalize_level(c,"??")=="??")
	testing.expect(t,compact_title(&b,skill(c,"LittleSplash1:1"))=="Assisted entry & exit")
	testing.expect(t,level(c,"SplashPrivate").kind=="level-reference")
	count := 0
	carried,dropped: map[string]bool
	for _,origin in b.migration.subskills { for id in origin.from { carried[id]=true } }
	for _,s in c.by_skill {
		testing.expect(t,len(s.subskills)>0 && len(strings.trim_space(s.name))>0)
		for sub in s.subskills {
			count += 1
			testing.expect(t,strings.has_prefix(sub.id,s.id) && sub.text!="" && sub.id in b.migration.subskills)
		}
	}
	testing.expect(t,count==963)
	cards := #load_directory(ASSETS+"reportcards")
	testing.expect(t,len(cards)==21)
	for file in cards {
		card: struct {
			level: string,
			skills: []Skill,
			dropped: []struct { old_id: string `json:"oldId"` },
		}
		if !testing.expect(t,json.unmarshal(file.data,&card)==nil) { return }
		l := level(c,card.level)
		if !testing.expect(t,l!=nil && l.source_sha256==digest(file.data) && len(l.skills)==len(card.skills)) { return }
		for s,i in card.skills {
			testing.expect(t,l.skills[i].id==s.id && len(l.skills[i].subskills)==len(s.subskills))
		}
		for drop in card.dropped { dropped[drop.old_id]=true }
	}
	for id,s in b.previous.by_skill {
		testing.expect(t,len(new_skills(&b.migration,id))>0)
		for sub in s.subskills { testing.expect(t,carried[sub.id]!=dropped[sub.id]) }
	}
}

@(test)
planner_and_migration :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	b: Bundle
	if !testing.expect(t,init(&b)) { return }
	l := level(&b.current,"Splash1")
	s := planned_skills(&b,l,"Splash1:6")
	testing.expect(t,len(s)==2 && s[0].id=="Splash1:6a" && s[1].id=="Splash1:6b")
	testing.expect(t,len(planned_skills(&b,l,"Splash7:10"))==0)
	m := &b.migration
	testing.expect(t,len(new_skills(m,"TeenAdult1:17"))==5)
	a := Old_Attempt{id="a",skill_id="Splash1:7",success=true}
	for sub in skill(&b.previous,a.skill_id).subskills { a.results[sub.id]="successful" }
	tr := translate(m,&b.current,a)
	testing.expect(t,len(tr)==2 && tr[0].success && tr[1].success && tr[0].skill_id<tr[1].skill_id)
	timed := skill(&b.current,"Splash7:10")
	a.skill_id = old_skills(m,timed.id)[0]
	for sub in timed.subskills { for id in m.subskills[sub.id].from { a.results[id]="successful" } }
	for pass in ([2]bool{false,true}) {
		a.success = pass
		result,ok := translate_to(m,timed,a)
		testing.expect(t,ok && result.success==pass)
	}
	origin := Subskill_Origin{from=[]string{"a","b"}}
	a.results["a"]="successful"
	testing.expect(t,criterion_success(origin,a))
	a.results["b"]="not_yet"
	testing.expect(t,!criterion_success(origin,a))
	testing.expect(t,!criterion_success({},a) && criterion_success({from_skill_success=true},a))
}
