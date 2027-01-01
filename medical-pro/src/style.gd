extends RefCounted
## Colours, fonts and the theme, in one place. Matches docs/mockups/app.html.

const GROUND := Color("0a3436")
const INK := Color("062526")
const PALE := Color("e9f5f1")
const SOFT := Color("b9d6d0")
const BUBBLE := Color("164b4d")
const PROBLEM := Color("b3123f")

## Used only for the four sections, so a colour always means the same thing.
const SECTIONS := {
	"S": Color("ff8463"), "O": Color("74c9f7"), "A": Color("ffd447"), "P": Color("62d9a3")
}

const FONT_FILE := preload("res://fonts/schibsted-grotesk.woff2")


static func font(weight: int, spacing: int = 0) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = FONT_FILE
	var weight_tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	variation.variation_opentype = {weight_tag: weight}
	variation.spacing_glyph = spacing
	return variation


static func box(color: Color, radius: int = 0, pad_x: int = 0, pad_y: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	return style


static func outline(color: Color, radius: int, width: int) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, radius)
	style.draw_center = false
	style.border_color = color
	style.set_border_width_all(width)
	return style


static func theme() -> Theme:
	var made := Theme.new()
	made.default_font = font(500)
	made.default_font_size = 16
	made.set_color("font_color", "Label", PALE)

	var normal := box(GROUND, 24, 22, 12)
	normal.border_color = PALE
	normal.set_border_width_all(2)
	var hover := normal.duplicate()
	hover.bg_color = BUBBLE
	var off := normal.duplicate()
	off.border_color = Color("55807c")
	for type in ["Button", "OptionButton"]:
		made.set_font("font", type, font(700))
		made.set_stylebox("normal", type, normal)
		made.set_stylebox("hover", type, hover)
		made.set_stylebox("pressed", type, hover)
		made.set_stylebox("disabled", type, off)
		made.set_stylebox("focus", type, outline(Color.WHITE, 24, 4))
		for state in ["", "_hover", "_pressed", "_focus", "_hover_pressed"]:
			made.set_color("font%s_color" % state, type, PALE)
		made.set_color("font_disabled_color", type, Color("8fb0ab"))

	made.set_constant("arrow_margin", "OptionButton", 16)

	# The one action that matters most in each state.
	made.set_type_variation("MainButton", "Button")
	var main := box(PALE, 24, 24, 14)
	made.set_stylebox("normal", "MainButton", main)
	made.set_stylebox("hover", "MainButton", box(Color.WHITE, 24, 24, 14))
	made.set_stylebox("pressed", "MainButton", main)
	made.set_stylebox("focus", "MainButton", outline(SECTIONS["A"], 24, 4))
	for state in ["", "_hover", "_pressed", "_focus", "_hover_pressed"]:
		made.set_color("font%s_color" % state, "MainButton", INK)

	# The demo's sample menu. The pressed one is the sample on screen.
	made.set_type_variation("SampleButton", "Button")
	made.set_stylebox("normal", "SampleButton", box(INK, 20, 14, 10))
	made.set_stylebox("hover", "SampleButton", box(BUBBLE, 20, 14, 10))
	for state in ["pressed", "hover_pressed"]:
		made.set_stylebox(state, "SampleButton", box(PALE, 20, 14, 10))
		made.set_color("font_%s_color" % state, "SampleButton", INK)

	made.set_stylebox("normal", "TextEdit", box(PALE, 14, 18, 16))
	made.set_stylebox("read_only", "TextEdit", box(SOFT, 14, 18, 16))
	made.set_stylebox("focus", "TextEdit", outline(SECTIONS["A"], 14, 4))
	made.set_font_size("font_size", "TextEdit", 17)
	made.set_constant("line_spacing", "TextEdit", 6)
	made.set_color("font_color", "TextEdit", INK)
	made.set_color("font_readonly_color", "TextEdit", INK)
	made.set_color("font_placeholder_color", "TextEdit", Color("3c6562"))
	made.set_color("caret_color", "TextEdit", INK)
	made.set_color("selection_color", "TextEdit", Color(SECTIONS["O"], 0.6))
	return made
