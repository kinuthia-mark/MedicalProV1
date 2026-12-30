extends SceneTree
## Screen tests: the real scene, laid out at laptop and phone sizes. No network.
##
## Run from the repository root:
##     godot --headless --path medical-pro --script res://tests/run_ui_tests.gd
## The process exits with code 1 if any check fails.

const Soap := preload("res://soap_logic.gd")
const FlowBands := preload("res://src/flow_bands.gd")

const COUGH := (
	"S | Dry cough for two weeks. | 2\nS | No fever. | 3,4\nO | Lungs clear. | 5\n"
	+ "O | Vital signs: Not documented | -\nA | Cough, likely viral. | 6\n"
	+ "P | Rest, fluids, honey. | 6\nP | No known allergies. | -\nEND"
)

var _failures := 0
var _checks := 0
var _viewport: SubViewport


func _initialize() -> void:
	_test_band_points()
	await _test_note_layout()
	await _test_picking()
	await _test_phone_layout()
	await _test_long_consultation()
	await _test_incomplete_note()
	print("\n%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok    ", label)
	else:
		_failures += 1
		print("  FAIL  ", label)


## Opens the app in its own viewport, so the size does not depend on a window.
func open_app(width: int, height: int) -> Control:
	if _viewport:
		_viewport.queue_free()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(width, height)
	root.add_child(_viewport)
	var app: Control = load("res://src/control.tscn").instantiate()
	_viewport.add_child(app)
	await settle()
	return app


func settle() -> void:
	for i in 6:
		await process_frame


func show_answer(app: Control, transcript: String, answer: String, reason := "STOP") -> void:
	var turns := Soap.split_turns(transcript)
	app.show_note(turns, Soap.parse_note(answer, turns.size(), reason))
	await settle()


func lit_bubbles(app: Control) -> Array:
	return range(app.bubbles.size()).filter(func(i): return app.bubbles[i].lit)


func _test_band_points() -> void:
	print("band shape")
	var points := FlowBands.band_points(Rect2(0, 10, 100, 40), Rect2(300, 200, 50, 20))
	var half := points.size() / 2
	check(points[0] == Vector2(100, 10), "starts at the bubble's top right")
	check(points[half - 1] == Vector2(300, 200), "reaches the block at the line's top")
	check(points[half] == Vector2(300, 220), "leaves the block at the line's bottom")
	check(points[points.size() - 1] == Vector2(100, 50), "ends at the bubble's bottom right")


func _test_note_layout() -> void:
	print("note on a laptop")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	check(app.bubbles.size() == 8, "one bubble per turn")
	check(app.blocks.size() == 4, "four blocks")
	check(app.bands.links.size() == 6, "one band per real source")
	var with_bands: Array = app.bands.links.map(func(l): return l.statement)
	check(not with_bands.has(3), "no band for a Not documented line")
	check(not with_bands.has(6), "no band for a line without a source")
	check(app.headline_label.text == "One line has no source.", "the headline is the result")
	var plan: Control = app.blocks[3]
	check(plan.get_global_rect().end.y <= 760.5, "the whole note fits a laptop screen")
	check(is_equal_approx(plan.get_global_rect().end.x, 1280.0), "blocks reach the right edge")
	var first: Dictionary = app.bands.links[0]
	var line: Rect2 = app.blocks[0].statement_rect(0)
	check(absf(first.to.position.y - line.position.y) < 1.0, "a band meets its line")
	check(line.size.y < 40.0, "a short line takes one row")


func _test_picking() -> void:
	print("picking a line")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	app.pick(1)
	check(lit_bubbles(app) == [2, 3], "both sources light up")
	check(app.bands.selected == 1, "its bands stand out")
	app.pick(0)
	check(lit_bubbles(app) == [1], "picking another line moves the light")
	app.pick(0)
	check(lit_bubbles(app).is_empty() and app.bands.selected == -1, "picking again clears it")


func _test_phone_layout() -> void:
	print("note on a phone")
	var app := await open_app(375, 812)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	var last_block: Control = app.blocks[3]
	var first_bubble: Control = app.bubbles[0]
	check(
		last_block.get_global_rect().end.y <= first_bubble.get_global_rect().position.y,
		"the note comes before the consultation"
	)
	check(not app.bands.visible, "no bands")
	for control: Control in [last_block, first_bubble, app.headline_label, app.copy_button]:
		check(control.get_global_rect().end.x <= 375.5, control.name + " fits the width")
	check(app.blocks[0].quote_text() == "", "no source shown yet")
	app.pick(0)
	await settle()
	check(app.blocks[0].quote_text().contains("cough for two weeks"), "the source opens under it")


func _test_long_consultation() -> void:
	print("long consultation")
	var app := await open_app(1280, 760)
	var talk := ""
	for i in 60:
		talk += "Patient: Point number %d.\n" % (i + 1)
	await show_answer(app, talk, "S | First | 1\nO | Mid | 30\nA | Late | 59\nP | Last | 60\nEND")
	app.scroll.scroll_vertical = 100000
	await settle()
	check(app.scroll.scroll_vertical > 1000, "the page scrolls")
	for link: Dictionary in app.bands.links:
		var bubble: Rect2 = app.bubbles[app.sources_of(link.statement)[0] - 1].get_global_rect()
		check(absf(link.from.end.x - bubble.end.x) < 1.0, "band stays on its bubble's edge")
		check(absf(link.from.position.y - bubble.position.y) < 1.0, "band stays level with it")
	app.pick(0)
	await settle()
	check(app.blocks[0].quote_text() != "", "a source scrolled off screen is quoted instead")


func _test_incomplete_note() -> void:
	print("incomplete note")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, "S | Dry cough | 2\nO | Lungs", "MAX_TOKENS")
	check(app.headline_label.text == "This note is incomplete.", "the headline says so")
	check(app.copy_button.disabled and app.save_button.disabled, "Copy and Save are off")
	check(app.blocks[1].torn and not app.blocks[3].torn, "the tear is where the AI stopped")
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	check(not app.copy_button.disabled, "a finished note can be copied")
	check(app.blocks.all(func(b): return not b.torn), "and has no tear")
