package rightrail

import "../internal/geometry"
import "../internal/icons"
import "../../contracts"
import "../../shared/ui/layout"
import "../../shared/ui/theme"

compose :: proc(p: ^geometry.Plan, s: ^contracts.State) {
	if raw_data(s.right_rail_actions) != nil {
		for a,i in s.right_rail_actions {
			geometry.add(p,geometry.rail_control(a,s.owner,geometry.rail(i,len(s.right_rail_actions),true)))
		}
		return
	}
	up := geometry.rail_control({id="up",icon=icons.Previous},nil,geometry.rail(0,2,true),true)
	up.kind,up.style.disabled = .Previous,s.page <= 0
	geometry.add(p,up)
	down := geometry.rail_control({id="down",icon=icons.Next},nil,geometry.rail(1,2,true),true)
	down.kind,down.style.disabled = .Next,s.page+1 >= s.page_count
	geometry.add(p,down)
}

draw :: proc(surface: layout.Surface, s: ^contracts.State) {
	if !contracts.has_track(s) { return }
	bar,thumb := geometry.track(s)
	layout.panel(surface,bar,theme.Background,theme.Muted,6,1)
	layout.panel(surface,thumb,theme.Blue,theme.Navy,6,1)
}
