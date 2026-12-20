package contracts

import "base:runtime"
import "core:fmt"
import "core:sync"
import "../platform/fonts"
import "../platform/gles"
import "../shared/ui/text"
import "../shared/ui/layout"
import "../shared/ui/theme"

Edit_Callback :: proc(rawptr, Button_Update)

has_track :: proc(s: ^State) -> bool {
	return raw_data(s.right_rail_actions) == nil && (s.page_count > 1 || s.always_show_page_position)
}

header_height :: proc(s: ^State) -> f32 {
	if s.split_header != nil { return Split_Header_Height }
	if s.fit_header || s.header_title_font_size > 25 { return 56 }
	return layout.Header_Height
}

header_left :: proc(s: ^State) -> f32 {
	left: f32 = s.hide_left_rail ? layout.Outer_Margin : layout.Content_Inset
	if s.header_start_fraction <= 0 { return left }
	width: f32 = theme.Width-2*layout.Content_Inset-layout.Gap
	if has_track(s) { width-=24 }
	return layout.Content_Inset+width*s.header_start_fraction+layout.Gap
}

info_label :: proc(s: ^State,buf: []byte) -> string {
	if s.progress_in_body || s.progress=="" { return s.primary_info }
	if s.primary_info=="" { return s.progress }
	return fmt.bprintf(buf,"%s · %s",s.primary_info,s.progress)
}

info_size :: proc(s: ^State) -> int {
	return s.primary_info_font_size > 0 ? min(128,s.primary_info_font_size) : 20
}

// Feature layouts need measured bounds before there is a drawing surface.
// This CPU-only shaping cache never uploads glyphs or creates a GL context.
@(private)
metrics: struct {
	mutex: sync.Mutex,
	cache: fonts.Cache,
	renderer: gles.Renderer,
}

@(fini,private)
release_metrics :: proc "contextless" () {
	context = runtime.default_context()
	fonts.destroy(&metrics.cache)
}

info_height :: proc(s: ^State) -> f32 {
	buf: [4096]byte
	label:=info_label(s,buf[:])
	if label=="" { return 0 }
	size:=info_size(s)
	width:=theme.Width-layout.Content_Inset-header_left(s)
	return max(30,wrapped_height(label,width,size)+4)
}

wrapped_height :: proc(label: string,width: f32,size: int) -> f32 {
	sync.mutex_lock(&metrics.mutex)
	defer sync.mutex_unlock(&metrics.mutex)
	if metrics.cache.buf==nil && fonts.init(&metrics.cache,&metrics.renderer)!="" { return 30 }
	lines:=text.fit({f=&metrics.cache},{w=width,h=theme.Height},label,{size=size,bold=true})
	// The reference reserves 1.12 times the measured line height.
	return lines.step*1.12*f32(lines.count)
}

body_rect :: proc(s: ^State) -> layout.Rect {
	left: f32 = s.hide_left_rail ? layout.Outer_Margin : layout.Content_Inset
	width := theme.Width-left-layout.Content_Inset
	if has_track(s) { width -= 24 }
	top: f32 = layout.Outer_Margin
	if !s.hide_header {
		top += header_height(s)+layout.Gap
		if h := info_height(s); h > 0 { top += h+layout.Gap }
	}
	height := theme.Height-top-layout.Outer_Margin
	if !s.hide_footer && s.footer_action != "" { height -= layout.Header_Height+layout.Outer_Margin+layout.Gap }
	return {left, top, width, height}
}
