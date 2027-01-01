extends Control
## The coloured bands that join each note line to the turns it came from.
## Drawn beneath the bubbles and blocks, so the joins stay clean.

const Style := preload("res://src/style.gd")
const STEPS := 24
const POUR_SECONDS := 0.9

## Each link is {from: Rect2, to: Rect2, color: Color, statement: int}, global.
var links: Array[Dictionary] = []:
	set(value):
		if value != links:
			links = value
			queue_redraw()

## The statement whose bands stand out, or -1 for all.
var selected := -1:
	set(value):
		selected = value
		queue_redraw()

var _poured := 1.0


## Outline from the right edge of one rectangle to the left edge of the other:
## along the top, then back along the bottom.
static func band_points(from: Rect2, to: Rect2) -> PackedVector2Array:
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var x := lerpf(from.end.x, to.position.x, t)
		top.append(Vector2(x, lerpf(from.position.y, to.position.y, smoothstep(0, 1, t))))
		bottom.append(Vector2(x, lerpf(from.end.y, to.end.y, smoothstep(0, 1, t))))
	bottom.reverse()
	return top + bottom


## Runs the bands across once, when a note opens.
func pour() -> void:
	if _reduced_motion():
		_set_poured(1.0)
		return
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_method(_set_poured, 0.0, 1.0, POUR_SECONDS)


func _draw() -> void:
	# Picked bands last, so they are never covered by faded ones.
	for picked_pass in [false, true]:
		for link in links:
			var strong: bool = selected == -1 or link.statement == selected
			if strong == picked_pass:
				_draw_band(link, strong)


func _draw_band(link: Dictionary, strong: bool) -> void:
	# A solid mix, not transparency, so overlapping bands do not add up.
	var color: Color = link.color if strong else Style.GROUND.lerp(link.color, 0.2)
	var points := band_points(link.from, link.to)
	var last := points.size() - 1
	var shown := int(ceil(STEPS * _poured))
	for i in shown:
		var quad := PackedVector2Array(
			[points[i], points[i + 1], points[last - i - 1], points[last - i]]
		)
		for corner in 4:
			quad[corner] -= global_position
		draw_primitive(quad, [color, color, color, color], [])
		draw_line(quad[0], quad[1], color, 1.0, true)
		draw_line(quad[2], quad[3], color, 1.0, true)


func _set_poured(value: float) -> void:
	_poured = value
	queue_redraw()


func _reduced_motion() -> bool:
	if not OS.has_feature("web"):
		return false
	var query := "matchMedia('(prefers-reduced-motion: reduce)').matches"
	return bool(JavaScriptBridge.eval(query))
