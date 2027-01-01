extends PanelContainer
## One turn of the consultation, drawn as a speech bubble.

const Style := preload("res://src/style.gd")
const CLINICIANS := ["doctor", "dr", "clinician", "nurse", "gp"]

var lit := false

var _clinician := true
var _used := false
var _narrow := false
var _speaker := Label.new()
var _text := Label.new()


func _init() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	_speaker.add_theme_font_size_override("font_size", 13)
	_speaker.add_theme_font_override("font", Style.font(700))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_speaker)
	column.add_child(_text)


## used is true when the note cites this turn, so a band leaves its right edge.
func setup(turn: Dictionary, number: int, used: bool) -> void:
	_speaker.text = turn.speaker if turn.speaker != "" else "Line %d" % number
	_text.text = turn.text
	_used = used
	var who: String = turn.speaker.to_lower()
	_clinician = who == "" or CLINICIANS.any(func(word): return who.begins_with(word))
	clear_lit()


## Without bands every bubble keeps its four round corners.
func set_narrow(narrow: bool) -> void:
	if narrow != _narrow:
		_narrow = narrow
		clear_lit()


func set_lit(color: Color) -> void:
	lit = true
	_paint(color, Style.INK, Style.INK)


func clear_lit() -> void:
	lit = false
	if _clinician:
		_paint(Style.BUBBLE, Style.PALE, Color("a5cbc5"))
	else:
		_paint(Style.PALE, Style.INK, Color("3c6562"))


func _paint(background: Color, text: Color, speaker: Color) -> void:
	var style := Style.box(background, 14, 16, 7)
	if _used and not _narrow:
		style.corner_radius_top_right = 0
		style.corner_radius_bottom_right = 0
	add_theme_stylebox_override("panel", style)
	_text.add_theme_color_override("font_color", text)
	_speaker.add_theme_color_override("font_color", speaker)
