package leftrail

import "../internal/geometry"
import "../internal/icons"
import "../../contracts"

compose :: proc(p: ^geometry.Plan, s: ^contracts.State, host: contracts.Presenter) {
	if s.hide_left_rail { return }
	if raw_data(s.left_rail_actions) != nil {
		for a,i in s.left_rail_actions {
			geometry.add(p,geometry.rail_control(a,s.owner,geometry.rail(i,len(s.left_rail_actions),false)))
		}
		return
	}
	count := s.can_back || s.back_rail_action != nil ? 2 : 1
	home := contracts.Rail_Action{id="home",icon=.Home,run=host.home}
	owner := host.owner
	if s.home_rail_action != nil { home,owner = s.home_rail_action^,s.owner }
	geometry.add(p,geometry.rail_control(home,owner,geometry.rail(count-1,count,false),true))
	if count == 2 {
		back := contracts.Rail_Action{id="back",icon=icons.Back,run=host.back}
		owner = host.owner
		if s.back_rail_action != nil { back,owner = s.back_rail_action^,s.owner }
		geometry.add(p,geometry.rail_control(back,owner,geometry.rail(0,2,false),true))
	}
}
