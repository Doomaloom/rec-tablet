package extract_curriculum

import "core:testing"
import c "../../curriculum"

@(test)
historical_version :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	previous: c.Catalog
	if !testing.expect(t, c.parse_catalog(&previous, c.PREVIOUS_JSON)) { return }
	testing.expect(t, version(previous.levels) == "templates-b50c7f987e101b7e")
}

@(test)
back_page_exceptions :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	template := read_template(`<p class="break-before-page"></p>
	<p><b>14. Front Crawl and Back Crawl (25-50 m each)</b><br>
	• Front Crawl<br>- Body on front<br>• Back Crawl<br>- Body on back<br>
	• Continuous, rhythmic flutter kick initiated from hips; slight knee bend; feet relaxed<br>- Relaxed breathing</p>
	<p><b>14. Water Smart Messages</b><br>Check the ice<br>• Snowmobilers are at risk<br>•Check the ice<br>Swim to Survive<br>• Unexpected entry</p>
	<p><b>12a. Obstructed Airway</b><br>• Assessment of degree of obstruction<br>- ask: "Are you choking?"<br>Selection of appropriate procedures:</p>`)
	if !testing.expect(t, len(template.sections) == 3) { return }
	stroke := back_skill("TeenAdult2:14", template.sections[0])
	if !testing.expect(t, len(stroke.subskills) == 4) { return }
	for sub in stroke.subskills[1:] {
		testing.expect(t, len(sub.group) == 1 && sub.group[0] == "Back Crawl")
	}
	water := back_skill("TeenAdult3:14", template.sections[1])
	testing.expect(t, len(water.subskills) == 3 && water.subskills[1].text == "Check the ice")
	airway := back_skill("Splash8:12a", template.sections[2])
	testing.expect(t, len(airway.subskills) == 2 && airway.subskills[1].text == "Selection of appropriate procedures:")
}

@(test)
front_columns :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	html :: `<table><tr><td class="rotate-cell">8a. Front Crawl 50 m</td><td class="rotate-cell">8b. Back Crawl 50 m</td></tr></table>
	<p class="break-before-page"></p><p><b>8. Swim each of the following strokes</b><br>• Minimum distance completed<br>Front Crawl<br>• Face in water<br>Back Crawl<br>• Ears in water</p>`
	level, err := extract("Lesson.html", transmute([]byte)string(html))
	if !testing.expect(t, err == "" && len(level.skills) == 2) { return }
	for s,i in level.skills {
		testing.expect(t, s.source_name == "Swim each of the following strokes")
		if !testing.expect(t, len(s.subskills) == 2) { return }
		testing.expect(t, s.subskills[0].text == "Minimum distance completed")
		testing.expect(t, s.subskills[1].text == (i == 0 ? "Face in water" : "Ears in water"))
	}
	water :: `<table><tr><td class="rotate-cell">10a. Water Smart Messages - Wear a Lifejacket</td><td class="rotate-cell">10b. Water Smart Messages - Swim to Survive</td></tr></table>
	<p class="break-before-page"></p><p><b>10. Water Smart Messages</b><br>• Participation required<br>Wear a Lifejacket<br>• Fasten it<br>Swim to Survive<br>• Swim to safety<br>Within Arms' Reach<br>• Stay close</p>`
	l, msg := extract("Lesson.html", transmute([]byte)string(water))
	testing.expect(t, msg == "" && len(l.unmapped_subskills) == 1 && l.unmapped_subskills[0].text == "Stay close")
	testing.expect(t, run(nil) != "")
}

@(test)
exact_class_attributes :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for sample in ([]string{
		`<td CLASS="rotate-cell">`,
		`<td title="class" class=rotate-cell>`,
		`<td data-class="ignored" disabled cLaSs = 'rotate-cell'>`,
		`<td title=" > class='ignored'" class="rotate-cell">`,
	}) {
		input := sample
		tag, classes, _ := token(&input)
		testing.expectf(t,tag=="td" && classes=="rotate-cell","%s gave %s",sample,classes)
	}
	for sample in ([]string{`<td data-class="rotate-cell">`, `<td title="class='rotate-cell'">`, `<td subclass=rotate-cell>`}) {
		input := sample
		_, classes, _ := token(&input)
		testing.expectf(t, classes=="","%s gave %s",sample,classes)
	}
}
