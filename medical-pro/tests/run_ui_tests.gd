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
	# A made-up key, so the app starts ready. These tests never send anything.
	OS.set_environment(Soap.KEY_ENV_VAR, "test-key")
	_test_band_points()
	await _test_note_layout()
	await _test_picking()
	await _test_phone_layout()
	await _test_long_consultation()
	await _test_incomplete_note()
	await _test_note_stays_with_its_talk()
	await _test_failed_replies()
	await _test_keyboard()
	await _test_no_key()
	await _test_demo()
	await _test_copy_result()
	await _test_save()
	await _test_real_samples_fit()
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
## With samples, it opens as the browser demo.
func open_app(width: int, height: int, samples: Array = []) -> Control:
	if _viewport:
		_viewport.queue_free()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(width, height)
	root.add_child(_viewport)
	var app: Control = load("res://src/control.tscn").instantiate()
	if not samples.is_empty():
		app.demo = true
		app.samples = samples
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
	var stuck: Array = app.scroll.get_child(0).find_children("*", "Control", true, false).filter(
		func(control): return control.mouse_filter == Control.MOUSE_FILTER_STOP
	)
	stuck.erase(app.input_field)
	check(stuck.is_empty(), "a swipe can start on anything (%d in the way)" % stuck.size())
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
	var screen := Rect2(0, 0, 1280, 760)
	for block: Control in app.blocks:
		check(screen.encloses(block.get_global_rect()), block.name + " stays in view")
	app.pick(0)
	await settle()
	check(screen.encloses(app.bubbles[0].get_global_rect()), "picking brings the source into view")
	check(screen.intersects(app.blocks[0].statement_rect(0)), "and keeps the line in view")
	check(app.blocks[0].quote_text() == "", "so it is not repeated under the line")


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


## A Gemini response with this answer, as the bytes the app receives.
func reply(answer: String, reason := "STOP") -> PackedByteArray:
	var candidate := {"content": {"parts": [{"text": answer}]}, "finishReason": reason}
	return JSON.stringify({"candidates": [candidate]}).to_utf8_buffer()


func _test_note_stays_with_its_talk() -> void:
	print("a note stays with its consultation")
	var app := await open_app(1280, 760)
	check(app.state == app.State.EDITING, "starts in the editor")
	app.receive(OK, 200, reply(COUGH))
	check(app.state == app.State.EDITING, "a reply nobody is waiting for is ignored")
	check(app.bubbles.is_empty(), "and shows no note")
	check(not app.begin(), "an empty consultation is not sent")

	app.input_field.text = Soap.EXAMPLE_TRANSCRIPT
	check(app.begin(), "a consultation can be sent")
	check(app.state == app.State.GENERATING, "waits for the reply")
	check(not app.input_field.editable, "the text is locked while waiting")
	check(app.cancel_button.visible and not app.generate_button.visible, "only Cancel is offered")
	app.cancel()
	check(app.state == app.State.EDITING and app.input_field.editable, "Cancel unlocks the text")
	check(app.input_field.text == Soap.EXAMPLE_TRANSCRIPT, "and keeps it")
	app.input_field.text = "Patient: A different person."
	app.receive(OK, 200, reply(COUGH))
	check(app.bubbles.is_empty(), "a reply that lands after Cancel is ignored")

	app.input_field.text = Soap.EXAMPLE_TRANSCRIPT
	app.begin()
	# Even if the text changed, the note must be shown beside what was sent.
	app.input_field.text = "Patient: A different person."
	app.receive(OK, 200, reply(COUGH))
	await settle()
	check(app.state == app.State.NOTE and app.bubbles.size() == 8, "shown beside what was sent")
	check(not app.input_field.is_visible_in_tree(), "the text cannot be edited under a note")
	check(not app.copy_button.disabled and not app.save_button.disabled, "can be copied and saved")
	app.receive(OK, 200, reply("S | Someone else | 1\nEND"))
	check(app.blocks[0].has_statement(1), "a second reply does not replace the note")
	app.show_editor()
	await settle()
	check(app.bubbles.is_empty() and app.bands.links.is_empty(), "editing removes the note")


func _test_failed_replies() -> void:
	print("failed replies")
	var app := await open_app(1280, 760)
	app.input_field.text = Soap.EXAMPLE_TRANSCRIPT
	var refused := '{"promptFeedback": {"blockReason": "SAFETY"}}'.to_utf8_buffer()
	var cases := [
		[HTTPRequest.RESULT_TIMEOUT, 0, PackedByteArray(), "timed out"],
		[OK, 429, PackedByteArray(), "rate limit"],
		[OK, 200, refused, "refused"],
		[OK, 200, reply("", "SAFETY"), "SAFETY"],
		[OK, 200, "not json".to_utf8_buffer(), "without writing a note"],
	]
	for case: Array in cases:
		app.begin()
		app.receive(case[0], case[1], case[2])
		check(app.state == app.State.EDITING, "back to the editor: " + case[3])
		check(app.subline_label.text.contains(case[3]), "says why: " + case[3])
		check(not app.generate_button.disabled, "can try again: " + case[3])
	check(app.input_field.text == Soap.EXAMPLE_TRANSCRIPT, "the consultation is kept")
	app.begin()
	app.receive(OK, 200, reply(COUGH, "MAX_TOKENS"))
	check(app.state == app.State.NOTE and app.copy_button.disabled, "a cut note can't be copied")


func _test_keyboard() -> void:
	print("keyboard")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	check(app.edit_button.has_focus(), "a new note puts the keyboard on its first button")
	for i in 3:
		await press(KEY_TAB)
	await press(KEY_ENTER)
	check(lit_bubbles(app) == [1], "Tab and Enter pick the first note line")


func press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		_viewport.push_input(event)
	await process_frame


func _test_no_key() -> void:
	print("no key")
	OS.set_environment(Soap.KEY_ENV_VAR, "")
	if FileAccess.file_exists(Soap.KEY_FILE):
		print("  skip  a key file is saved on this computer")
		return
	var app := await open_app(1280, 760)
	check(app.generate_button.disabled, "nothing can be sent")
	check(app.subline_label.text.contains("gemini_api_key.txt"), "says where the key goes")


func _test_demo() -> void:
	print("browser demo")
	# With a key present, so the checks prove the demo leaves it alone.
	OS.set_environment(Soap.KEY_ENV_VAR, "test-key")
	var shown := {"name": "Whole", "transcript": Soap.EXAMPLE_TRANSCRIPT, "answer": COUGH}
	shown.merge({"finish_reason": "STOP", "model": "test-model", "recorded": "2026-12-30"})
	shown["note_origin"] = "AI output, edited by hand"
	var cut := shown.duplicate()
	cut.merge({"name": "Cut", "answer": "S | Dry cough. | 2", "finish_reason": "MAX_TOKENS"}, true)
	for width: int in [1280, 375]:
		var app := await open_app(width, 760, [shown, cut, shown])
		check(app.state == app.State.NOTE and app.bubbles.size() == 8, "opens on a finished note")
		check(app._api_key == "", "never reads a key")
		for button: Button in [app.generate_button, app.edit_button, app.example_button]:
			check(not button.is_visible_in_tree(), "hides " + button.text)
		var line: String = app.origin_label.text
		check(line.contains("Live notes are in the desktop app."), "says where live notes are")
		check(line.contains("AI output, edited by hand"), "says how the note was made")
		check(line.contains("test-model") and line.contains("2026-12-30"), "and when, and by what")
		check(app.sample_buttons.size() == 3, "offers three samples")
		for button: Button in app.sample_buttons:
			var rect := button.get_global_rect()
			check(rect.position.x >= 0 and rect.end.x <= width, "fits: " + button.text)
			check(rect.size.y >= 40, "and is big enough to tap")
		if width == 1280:
			var tops: Array = app.sample_buttons.map(func(button): return button.global_position.y)
			check(tops.min() == tops.max(), "samples share one row on a laptop")
			var page: Control = app.scroll.get_child(0)
			check(page.size.y <= 760, "the demo note fits a laptop screen")
		else:
			check(app.blocks[0].statement_rect(0).size.y >= 44, "note lines are big enough to tap")
		check(app.sample_buttons[0].button_pressed, "marks the open sample")
		app.sample_buttons[1].pressed.emit()
		await settle()
		check(app.copy_button.disabled and app.blocks[0].torn, "switches to the cut sample")
		check(app.subline_label.text.contains("Copy and Save are off"), "and explains it")
		check(app.sample_buttons[1].has_focus(), "keeps the keyboard on the sample")
		var pressed: Array = app.sample_buttons.map(func(button): return button.button_pressed)
		check(pressed == [false, true, false], "only one sample is marked")


## A browser can refuse the clipboard, and pasting an older note would be unsafe.
func _test_copy_result() -> void:
	print("Copy result")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	app.show_copy_result(true)
	check(app.copy_button.text == "Copied", "says so when the note was copied")
	app.show_copy_result(false)
	check(app.copy_button.text == "Copy note", "never says Copied when it was refused")
	check(app.subline_label.text.begins_with("Nothing was copied."), "and says what happened")


func _test_save() -> void:
	print("Save")
	var app := await open_app(1280, 760)
	await show_answer(app, Soap.EXAMPLE_TRANSCRIPT, COUGH)
	var typed := ProjectSettings.globalize_path("user://test-note")
	var saved := typed + ".txt"
	DirAccess.remove_absolute(saved)
	await _save_as(app, typed)
	var note := Soap.note_as_text(app._note) + "\n"
	check(FileAccess.get_file_as_string(saved) == note, "a name without .txt is saved as .txt")

	var older := FileAccess.open(saved, FileAccess.WRITE)
	older.store_string("older note")
	older.close()
	await _save_as(app, typed)
	check(FileAccess.get_file_as_string(saved) == "older note", "never replaces a file unasked")
	DirAccess.remove_absolute(saved)


func _save_as(app: Control, path: String) -> void:
	app.save_button.pressed.emit()
	app.save_dialog.current_path = path
	app.save_dialog.get_ok_button().pressed.emit()
	await settle()


func _test_real_samples_fit() -> void:
	print("recorded samples on a laptop")
	var files := ["cough", "child-fever", "cut-short"].map(
		func(name): return load("res://samples/%s.json" % name).data
	)
	var app := await open_app(1280, 760, files)
	for i in files.size():
		app.open_sample(i)
		await settle()
		var height: float = app.scroll.get_child(0).size.y
		check(height <= 760, "%s fits (%d px)" % [files[i].name, height])
