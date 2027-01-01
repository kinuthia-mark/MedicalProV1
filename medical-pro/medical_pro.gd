extends Control
## Medical-Pro: turns a consultation into a SOAP note and shows where each line came from.
##
## This script holds the app's states and wires the screen together. Building the
## request and reading the reply live in soap_logic.gd, so they can be tested alone.

enum State { EDITING, GENERATING, NOTE }

const Soap := preload("res://soap_logic.gd")
const Style := preload("res://src/style.gd")
const TurnBubble := preload("res://src/turn_bubble.gd")
const SectionBlock := preload("res://src/section_block.gd")
const FlowBands := preload("res://src/flow_bands.gd")

## Real AI answers to made-up consultations, recorded with tools/record_sample.gd.
const SAMPLES := [
	preload("res://samples/cough.json"),
	preload("res://samples/child-fever.json"),
	preload("res://samples/cut-short.json"),
]

## Below this width the note is stacked above the consultation, without bands.
const NARROW_WIDTH := 900.0

## The browser demo shows recorded samples and never reads a key or calls Gemini.
var demo := OS.has_feature("web") or "--demo" in OS.get_cmdline_user_args()
var samples: Array = SAMPLES.map(func(file): return file.data)
var sample_buttons: Array[Button] = []

var state := State.EDITING
var bubbles: Array[TurnBubble] = []
var blocks: Array[SectionBlock] = []

var _api_key := ""
var _turns: Array[Dictionary] = []
var _note := {}
var _narrow := false
# One entry per band: which turn and statement it joins, and which slice of each.
var _joins: Array[Dictionary] = []
# Kept here because the browser's callbacks stop working once Godot frees them.
var _on_web_copied := JavaScriptBridge.create_callback(func(_args): show_copy_result(true))
var _on_web_refused := JavaScriptBridge.create_callback(func(_args): show_copy_result(false))

@onready var scroll: ScrollContainer = %Scroll
@onready var bands: FlowBands = %Bands
@onready var headline_label: Label = %Headline
@onready var subline_label: Label = %Subline
@onready var origin_label: Label = %Origin
@onready var input_field: TextEdit = %TranscriptInput
@onready var example_button: Button = %ExampleButton
@onready var template_picker: OptionButton = %TemplatePicker
@onready var generate_button: Button = %GenerateButton
@onready var cancel_button: Button = %CancelButton
@onready var edit_button: Button = %EditButton
@onready var save_button: Button = %SaveButton
@onready var copy_button: Button = %CopyButton
@onready var save_dialog: FileDialog = %SaveDialog
@onready var http_request: HTTPRequest = %HTTPRequest


func _ready() -> void:
	if OS.has_feature("web"):
		# Browsers count physical pixels, so text on a phone would be tiny.
		get_window().content_scale_factor = DisplayServer.screen_get_scale()
	_dress()
	example_button.pressed.connect(func(): input_field.text = Soap.EXAMPLE_TRANSCRIPT)
	generate_button.pressed.connect(_on_generate_pressed)
	cancel_button.pressed.connect(cancel)
	edit_button.pressed.connect(show_editor)
	copy_button.pressed.connect(_on_copy_pressed)
	save_button.pressed.connect(_on_save_pressed)
	save_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	# With only one file type in the scene, Godot adds .txt to a typed name itself.
	save_dialog.current_file = "soap-note.txt"
	save_dialog.file_selected.connect(_on_save_path_chosen)
	http_request.timeout = Soap.REQUEST_TIMEOUT_SECONDS
	http_request.request_completed.connect(
		func(result, code, _headers, body): receive(result, code, body)
	)
	for template_name in Soap.TEMPLATES:
		template_picker.add_item(template_name)
	for section in Soap.SECTION_NAMES:
		var block := SectionBlock.new()
		block.name = "Block" + section
		block.picked.connect(pick)
		%Note.add_child(block)
		blocks.append(block)

	resized.connect(_fit_width)
	if demo:
		_start_demo()
		return
	_api_key = Soap.load_api_key(OS.get_environment(Soap.KEY_ENV_VAR))
	show_editor()


func _process(_delta: float) -> void:
	# Text wrapping moves lines after layout, so follow the real positions. Bands
	# redraw only when a link changes.
	if bands.visible:
		_hold_note_in_view()
		bands.links = _current_links()


func _start_demo() -> void:
	%Samples.visible = true
	origin_label.visible = true
	%Top.add_theme_constant_override("margin_top", 6)
	var one_at_a_time := ButtonGroup.new()
	for i in samples.size():
		var button := Button.new()
		button.text = samples[i].name
		button.theme_type_variation = "SampleButton"
		button.toggle_mode = true
		button.button_group = one_at_a_time
		button.pressed.connect(open_sample.bind(i))
		%Samples.add_child(button)
		sample_buttons.append(button)
	open_sample(0)


## Shows a recorded note through the same code that reads a live one.
func open_sample(index: int) -> void:
	var sample: Dictionary = samples[index]
	var turns := Soap.split_turns(sample.transcript)
	show_note(turns, Soap.parse_note(sample.answer, turns.size(), sample.finish_reason))
	_show_actions([save_button, copy_button])
	origin_label.text = (
		"Made-up patient. %s, %s, %s. Live notes are in the desktop app."
		% [sample.note_origin, sample.model, sample.recorded]
	)
	sample_buttons[index].button_pressed = true
	sample_buttons[index].grab_focus(true)


## The consultation as editable text, with the four blocks still empty.
func show_editor() -> void:
	state = State.EDITING
	input_field.editable = true
	_note = {}
	_turns = []
	_clear_bubbles()
	for i in blocks.size():
		blocks[i].setup_empty(Soap.SECTION_NAMES.keys()[i])
	generate_button.disabled = _api_key.is_empty()
	if _api_key.is_empty():
		var key_path := ProjectSettings.globalize_path(Soap.KEY_FILE)
		_say(
			"Add a Gemini key first.",
			"Set %s, or save your key in %s, then restart." % [Soap.KEY_ENV_VAR, key_path]
		)
	else:
		_say("Paste a consultation.", "Each line of the note will show who said it.")
	_show_actions([example_button, template_picker, generate_button])
	_fit_width()


## Locks the consultation and keeps the turns being sent. Returns false if there are none.
func begin() -> bool:
	_turns = Soap.split_turns(input_field.text)
	if _turns.is_empty():
		_say("Paste a consultation.", "There is no text yet. Paste some, or press Load example.")
		return false
	state = State.GENERATING
	input_field.editable = false
	_say("Writing the note.", "This can take up to a minute.")
	_show_actions([cancel_button])
	_fit_width()
	return true


func cancel() -> void:
	http_request.cancel_request()
	show_editor()


## Handles Gemini's reply. A reply is only wanted while the app is waiting, so
## one that lands late can never put a note beside another consultation.
func receive(result: int, code: int, body: PackedByteArray) -> void:
	if state != State.GENERATING:
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail(Soap.network_error_message(result))
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if code != 200:
		_fail(Soap.api_error_message(code, data))
		return
	var reply := Soap.read_reply(data)
	if reply.blocked != "":
		_fail("Gemini refused this consultation (%s)." % reply.blocked)
		return
	var note := Soap.parse_note(reply.answer, _turns.size(), reply.finish_reason)
	if note.statements.is_empty():
		var reason: String = reply.finish_reason if reply.finish_reason else "no reason given"
		_fail("Gemini stopped without writing a note (%s). Try again." % reason)
		return
	show_note(_turns, note)


## The finished note beside the turns that produced it.
func show_note(turns: Array, note: Dictionary) -> void:
	state = State.NOTE
	_turns.assign(turns)
	_note = note
	_clear_bubbles()
	_plan_joins()
	var cited := _joins.map(func(join): return join.turn)
	for i in _turns.size():
		var bubble := TurnBubble.new()
		bubble.name = "Turn%d" % (i + 1)
		%Bubbles.add_child(bubble)
		bubble.setup(_turns[i], i + 1, cited.has(i))
		bubbles.append(bubble)

	var stopped_in := ""
	if note.incomplete == "stopped":
		stopped_in = note.statements[-1].section
	for i in blocks.size():
		var section: String = Soap.SECTION_NAMES.keys()[i]
		blocks[i].setup(section, _lines_for(section), section == stopped_in)

	var usable: bool = note.incomplete == ""
	copy_button.disabled = not usable
	save_button.disabled = not usable
	copy_button.text = "Copy note"
	var why := "Copy and Save are off, so half a note can't be used by mistake."
	if usable:
		why = "Pick a line to see who said it. This is an AI draft, so a clinician must check it."
	_say(Soap.headline(note), why)
	_show_actions([edit_button, save_button, copy_button])
	_fit_width()
	scroll.scroll_vertical = 0
	bands.pour()


## Lights up the turns behind one note line. Picking it again clears it.
func pick(statement_index: int) -> void:
	var chosen: int = -1 if statement_index == bands.selected else statement_index
	bands.selected = chosen
	for bubble in bubbles:
		bubble.clear_lit()
	var sources := sources_of(chosen)
	for turn: int in sources:
		var bubble := bubbles[turn - 1]
		bubble.set_lit(Style.SECTIONS[_note.statements[chosen].section])
	# The source opens under the line only when both cannot be on screen together.
	var side_by_side := not _narrow and _note_fits()
	for block in blocks:
		block.select(chosen, not side_by_side)
	if side_by_side and not sources.is_empty():
		scroll.ensure_control_visible(bubbles[sources[0] - 1])


## Turn numbers, from 1, behind a statement. Empty for -1.
func sources_of(statement_index: int) -> Array:
	return [] if statement_index == -1 else _note.statements[statement_index].sources


func _dress() -> void:
	theme = Style.theme()
	%Header.add_theme_stylebox_override("panel", Style.box(Style.INK, 0, 36, 14))
	%BrandName.add_theme_font_override("font", Style.font(900))
	for section in Style.SECTIONS:
		var swatch := ColorRect.new()
		swatch.color = Style.SECTIONS[section]
		swatch.custom_minimum_size = Vector2(11, 22)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		%Brand.add_child(swatch)
	var gap := Control.new()
	gap.custom_minimum_size.x = 10
	%Brand.add_child(gap)
	%Brand.move_child(%BrandName, -1)
	headline_label.add_theme_font_override("font", Style.font(900, -2))
	subline_label.add_theme_color_override("font_color", Style.SOFT)
	origin_label.add_theme_color_override("font_color", Style.SOFT)


## Lays the page out for the current width: side by side, or stacked.
func _fit_width() -> void:
	_narrow = size.x < NARROW_WIDTH
	var has_note := not _note.is_empty()
	var side := 18 if _narrow else 36
	var header: StyleBox = %Header.get_theme_stylebox("panel")
	header.content_margin_left = side
	header.content_margin_right = side
	header.content_margin_top = 8 if demo else 14
	header.content_margin_bottom = header.content_margin_top
	%Bar.vertical = _narrow
	%Top.add_theme_constant_override("margin_left", side)
	%Top.add_theme_constant_override("margin_right", side)
	headline_label.add_theme_font_size_override("font_size", 38 if _narrow else 61)
	%Row.vertical = _narrow
	_fit_row.call_deferred(%Actions)
	_fit_row.call_deferred(%Samples)

	%Columns.vertical = _narrow
	var gap := 150 if has_note else 36
	%Columns.add_theme_constant_override("separation", 0 if _narrow else gap)
	%Columns.move_child(%Talk, 1 if _narrow and has_note else 0)
	%Talk.add_theme_constant_override("margin_left", side)
	%Talk.add_theme_constant_override("margin_right", side if _narrow else 0)
	%Talk.add_theme_constant_override("margin_top", 24 if _narrow and has_note else 4)
	%Talk.add_theme_constant_override("margin_bottom", 16)
	input_field.visible = not has_note
	input_field.custom_minimum_size.y = 300 if _narrow else 0
	%Bubbles.visible = has_note
	bands.visible = has_note and not _narrow
	%Note.size_flags_vertical = SIZE_SHRINK_BEGIN if bands.visible else SIZE_FILL
	%Note.custom_minimum_size.y = 0
	%NoteHold.add_theme_constant_override("margin_top", 0)
	for block in blocks:
		block.set_narrow(_narrow)
	for bubble in bubbles:
		bubble.set_narrow(_narrow)
	_let_swipes_through()


## Buttons and panels keep touches to themselves by default, so a swipe that
## starts on one would not scroll the page. The text box scrolls itself.
func _let_swipes_through() -> void:
	for control: Control in scroll.get_child(0).find_children("*", "Control", true, false):
		if control.mouse_filter == MOUSE_FILTER_STOP and control != input_field:
			control.mouse_filter = MOUSE_FILTER_PASS


## Keeps the buttons on one row when there is room. Deferred, because a button
## that has just been shown does not know its size yet.
func _fit_row(row: Control) -> void:
	var width := 0.0
	for button: Control in row.get_children():
		if button.visible:
			width += button.get_combined_minimum_size().x + 8
	row.custom_minimum_size.x = 0.0 if _narrow else width


func _note_fits() -> bool:
	return %Note.size.y <= scroll.size.y


## Fills the screen with the note, and keeps it there while a long consultation
## scrolls past beside it. A note taller than the screen scrolls normally.
func _hold_note_in_view() -> void:
	var top: float = %NoteHold.global_position.y - scroll.global_position.y + scroll.scroll_vertical
	%Note.custom_minimum_size.y = maxf(0, scroll.size.y - top)
	var room: float = maxf(0, %Talk.size.y - %Note.size.y)
	var offset := clampf(scroll.scroll_vertical - top, 0, room) if _note_fits() else 0.0
	%NoteHold.add_theme_constant_override("margin_top", int(offset))


func _say(headline: String, subline: String) -> void:
	headline_label.text = headline
	subline_label.text = subline


func _show_actions(shown: Array) -> void:
	for button: Control in %Actions.get_children():
		button.visible = button in shown
	# The pressed button may just have gone, so keep the keyboard somewhere useful.
	shown[0].grab_focus(true)


func _clear_bubbles() -> void:
	bands.selected = -1
	bands.links = []
	_joins = []
	for bubble in bubbles:
		%Bubbles.remove_child(bubble)
		bubble.queue_free()
	bubbles = []


func _lines_for(section: String) -> Array:
	var lines := []
	for i in _note.statements.size():
		var statement: Dictionary = _note.statements[i]
		if statement.section == section:
			var quote := PackedStringArray()
			for turn: int in statement.sources:
				var said: Dictionary = _turns[turn - 1]
				quote.append(said.speaker + ": " + said.text if said.speaker else said.text)
			var line := {"index": i, "text": statement.text, "state": statement.state}
			line["quote"] = "\n".join(quote)
			lines.append(line)
	return lines


## When several bands share an edge, each gets an equal slice of it.
func _plan_joins() -> void:
	var uses := {}
	for i in _note.statements.size():
		var sources: Array = _note.statements[i].sources
		for slot in sources.size():
			var turn: int = sources[slot] - 1
			var used: int = uses.get(turn, 0)
			uses[turn] = used + 1
			var join := {"turn": turn, "turn_slot": used, "statement": i}
			join.merge({"slot": slot, "of": sources.size()})
			_joins.append(join)
	for join in _joins:
		join["turn_of"] = uses[join.turn]


func _current_links() -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	for join in _joins:
		var section: String = _note.statements[join.statement].section
		var block := blocks[Soap.SECTION_NAMES.keys().find(section)]
		var to := block.statement_rect(join.statement)
		# Bands end at the block's edge, not at the text inside it.
		to.position.x = block.global_position.x
		(
			links
			. append(
				{
					"from":
					_slice(bubbles[join.turn].get_global_rect(), join.turn_slot, join.turn_of),
					"to": _slice(to, join.slot, join.of),
					"color": Style.SECTIONS[section],
					"statement": join.statement,
				}
			)
		)
	return links


func _slice(rect: Rect2, slot: int, of: int) -> Rect2:
	var height := rect.size.y / of
	return Rect2(rect.position.x, rect.position.y + height * slot, rect.size.x, height)


func _on_generate_pressed() -> void:
	if not begin():
		return
	var err := http_request.request(
		Soap.request_url(),
		Soap.request_headers(_api_key),
		HTTPClient.METHOD_POST,
		Soap.request_body(input_field.text, _selected_template())
	)
	if err != OK:
		_fail("The request could not be sent (code %d)." % err)


## Back to the editor, with the text kept and the problem in words.
func _fail(message: String) -> void:
	show_editor()
	_say("No note this time.", message)


func _on_copy_pressed() -> void:
	var text := Soap.note_as_text(_note)
	if not OS.has_feature("web"):
		DisplayServer.clipboard_set(text)
		show_copy_result(true)
		return
	# Godot's own web clipboard call hides a refusal, so ask the browser directly.
	var clipboard: JavaScriptObject = JavaScriptBridge.get_interface("navigator").clipboard
	if clipboard == null:
		show_copy_result(false)
		return
	clipboard.writeText(text).then(_on_web_copied, _on_web_refused)


func show_copy_result(copied: bool) -> void:
	copy_button.text = "Copied" if copied else "Copy note"
	if not copied:
		subline_label.text = "Nothing was copied. The browser blocked it, so use Save instead."


func _on_save_pressed() -> void:
	if OS.has_feature("web"):
		# A page can't open the visitor's folders, so the note is a download.
		var text := Soap.note_as_text(_note) + "\n"
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), "soap-note.txt", "text/plain")
	else:
		save_dialog.popup_centered()


func _on_save_path_chosen(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		subline_label.text = "Could not save (error %d)." % FileAccess.get_open_error()
		return
	file.store_string(Soap.note_as_text(_note) + "\n")
	file.close()
	subline_label.text = "Saved to " + path.get_file()


func _selected_template() -> String:
	return template_picker.get_item_text(template_picker.selected)
