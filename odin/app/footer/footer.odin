package footer

import "../internal/geometry"
import "../../contracts"
import "../../shared/ui/theme"
import "../../shared/ui/layout"

compose :: proc(p: ^geometry.Plan, s: ^contracts.State, host: contracts.Presenter) {
	if s.hide_footer || s.footer_action == "" { return }
	geometry.add(p,{box={theme.Width-layout.Content_Inset-208,theme.Height-layout.Outer_Margin-layout.Header_Height,208,layout.Header_Height},
	                id="submit",label=s.footer_action,owner=host.owner,run=host.submit,
	                style={disabled=!s.can_submit,fill=theme.Accent,ink=theme.On_Action,size=20,minimum=12}})
}
