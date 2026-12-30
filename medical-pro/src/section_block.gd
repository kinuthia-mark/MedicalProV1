extends MarginContainer
## One of the four big S, O, A, P blocks: a giant letter and the note lines.

signal picked(statement_index: int)

const Style := preload("res://src/style.gd")
const TITLES := {"S": "Subjective", "O": "Objective", "A": "Assessment", "P": "Plan"}
const HINTS := {
	"S": "What the patient says.",
	"O": "What the examination finds.",
	"A": "What the clinician thinks it is.",
	"P": "What happens next.",
}

# The torn bottom edge, as (share of the width, distance up from the bottom).
const TEAR: Array[Vector2] = [
	Vector2(1, 34),
	Vector2(.92, 0),
	Vector2(.84, 30),
	Vector2(.75, 4),
	Vector2(.66, 36),
	Vector2(.57, 0),
	Vector2(.48, 28),
	Vector2(.39, 2),
	Vector2(.3, 34),
	Vector2(.21, 0),
	Vector2(.12, 30),
	Vector2(.05, 6),
	Vector2(0, 32),
]

var torn := false

var _section := "S"
var _narrow := false
var _body := VBoxContainer.new()
var _rows := {}
var _quotes := {}


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 0)
	add_child(_body)


## Before there is a note: the block says what it will hold.
func setup_empty(section: String) -> void:
	_start(section, false)
	_add_plain(HINTS[section])


## statements: Array of {index, text, state, quote}. torn marks where the AI stopped.
func setup(section: String, statements: Array, is_torn: bool) -> void:
	_start(section, is_torn)
	for statement: Dictionary in statements:
		match statement.state:
			"ok":
				_add_line(statement)
			"check":
				_add_flagged(statement)
			_:
				_add_plain(statement.text)
	if torn:
		var stop := _label("The AI stopped here. Steps may be missing.", 19, 800)
		stop.add_theme_color_override("font_color", Color("7d0d2d"))
		_body.add_child(_indented(stop, 0))
	elif statements.is_empty():
		_add_plain("Nothing was written for this section.")


func set_narrow(narrow: bool) -> void:
	_narrow = narrow
	add_theme_constant_override("margin_left", 64 if narrow else 122)
	add_theme_constant_override("margin_right", 14 if narrow else 32)
	add_theme_constant_override("margin_top", 14 if narrow else 10)
	add_theme_constant_override("margin_bottom", (16 if narrow else 12) + (36 if torn else 0))
	custom_minimum_size.y = 0 if narrow else 112
	for row: Control in _rows.values():
		# Big enough for a fingertip.
		row.custom_minimum_size.y = 44 if narrow else 0
	queue_redraw()


## Marks one line as picked, or none with -1. The source opens under it on request.
func select(statement_index: int, show_quote: bool) -> void:
	for index: int in _rows:
		var row: Control = _rows[index]
		if row is Button:
			row.set_pressed_no_signal(index == statement_index)
			_quotes[index].visible = show_quote and index == statement_index


func statement_rect(statement_index: int) -> Rect2:
	return _rows[statement_index].get_global_rect()


func has_statement(statement_index: int) -> bool:
	return _rows.has(statement_index)


## The source text open in this block, or "".
func quote_text() -> String:
	for quote: Control in _quotes.values():
		if quote.visible:
			return quote.get_child(0).text
	return ""


func _draw() -> void:
	var shape := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0)])
	if torn:
		for point in TEAR:
			shape.append(Vector2(point.x * size.x, size.y - point.y))
	else:
		shape.append(size)
		shape.append(Vector2(0, size.y))
	draw_colored_polygon(shape, Style.SECTIONS[_section])
	var font_size := 62 if _narrow else 118
	var baseline := Vector2(16, 62) if _narrow else Vector2(18, 98)
	draw_string(
		Style.font(900), baseline, _section, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Style.INK
	)


func _start(section: String, is_torn: bool) -> void:
	_section = section
	torn = is_torn
	_rows.clear()
	_quotes.clear()
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	var title := _label(TITLES[section], 15, 700)
	_body.add_child(_indented(title, 0))
	set_narrow(_narrow)


func _add_line(statement: Dictionary) -> void:
	var line := Button.new()
	line.toggle_mode = true
	line.text = statement.text
	line.alignment = HORIZONTAL_ALIGNMENT_LEFT
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_override("font", Style.font(600))
	line.add_theme_font_size_override("font_size", 19)
	line.add_theme_stylebox_override("normal", Style.box(Color.TRANSPARENT, 8, 10, 3))
	line.add_theme_stylebox_override("hover", Style.box(Color(1, 1, 1, 0.35), 8, 10, 3))
	line.add_theme_stylebox_override("pressed", Style.box(Style.INK, 8, 10, 3))
	line.add_theme_stylebox_override("hover_pressed", Style.box(Style.INK, 8, 10, 3))
	line.add_theme_stylebox_override("focus", _focus_ring())
	for state in ["", "_hover", "_focus"]:
		line.add_theme_color_override("font%s_color" % state, Style.INK)
	for state in ["_pressed", "_hover_pressed"]:
		line.add_theme_color_override("font%s_color" % state, Color.WHITE)
	var index: int = statement.index
	line.pressed.connect(func(): picked.emit(index))
	_body.add_child(line)
	_rows[index] = line

	var quote := PanelContainer.new()
	quote.add_theme_stylebox_override("panel", Style.box(Color(1, 1, 1, 0.55), 8, 10, 8))
	quote.add_child(_label(statement.quote, 16, 500))
	quote.visible = false
	_body.add_child(quote)
	_quotes[index] = quote


func _add_flagged(statement: Dictionary) -> void:
	var panel := PanelContainer.new()
	var style := Style.box(Color.WHITE, 8, 12, 6)
	style.border_color = Style.PROBLEM
	style.set_border_width_all(3)
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	var warning := _label("No source given. Check it.", 15, 800)
	warning.add_theme_color_override("font_color", Style.PROBLEM)
	column.add_child(warning)
	column.add_child(_label(statement.text, 19, 600))
	panel.add_child(column)
	_body.add_child(panel)
	_rows[statement.index] = panel


func _add_plain(text: String) -> void:
	_body.add_child(_indented(_label(text, 17, 500), 5))


## Lines text up with the note lines, which have their own padding.
func _indented(child: Control, pad_y: int) -> MarginContainer:
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 10)
	indent.add_theme_constant_override("margin_top", pad_y)
	indent.add_theme_constant_override("margin_bottom", pad_y)
	indent.add_child(child)
	return indent


func _label(text: String, font_size: int, weight: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("font", Style.font(weight))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Style.INK)
	return label


## Dark outside and white inside, so it shows on the block and on a picked line.
func _focus_ring() -> StyleBoxFlat:
	var ring := Style.outline(Color.WHITE, 8, 3)
	ring.shadow_color = Style.INK
	ring.shadow_size = 3
	return ring
