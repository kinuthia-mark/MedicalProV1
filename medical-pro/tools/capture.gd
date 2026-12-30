extends SceneTree
## Saves a picture of the app for the README, or for checking the layout by eye.
## Needs a real renderer (not --headless). In CI it runs under xvfb:
##     godot --path medical-pro --rendering-driver opengl3 \
##         --script res://tools/capture.gd -- out.png [scene] [width] [height] [picked line]
## scene is flagged (default), complete, cut, long or editor.

const Soap := preload("res://soap_logic.gd")

## The scenes that show a recorded sample, by its place in the demo.
const SAMPLE_SCENES := {"complete": 0, "flagged": 1, "cut": 2}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	args.append_array(["", "", "", "", ""].slice(args.size()))
	var out_path: String = args[0] if args[0] else "screenshot.png"
	var scene: String = args[1] if args[1] else "flagged"

	var viewport := SubViewport.new()
	viewport.size = Vector2i(int(args[2]) if args[2] else 1280, int(args[3]) if args[3] else 760)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var app: Control = load("res://src/control.tscn").instantiate()
	app.demo = SAMPLE_SCENES.has(scene)
	viewport.add_child(app)
	await process_frame

	var child: Dictionary = app.samples[1]
	if app.demo:
		app.open_sample(SAMPLE_SCENES[scene])
	elif scene == "long":
		var turns := Soap.split_turns((child.transcript + "\n").repeat(5))
		var answer: String = child.answer.replace("| 6", "| 27")
		app.show_note(turns, Soap.parse_note(answer, turns.size(), "STOP"))
	else:
		app.input_field.text = child.transcript
	if args[4]:
		# Pick as a person would, once the page has settled.
		await create_timer(0.3).timeout
		app.pick(int(args[4]))

	# Long enough for the bands to finish pouring.
	await create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var err := image.save_png(out_path)
	print("Saved %s (%dx%d), error %d" % [out_path, image.get_width(), image.get_height(), err])
	quit(err)
