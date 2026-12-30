extends SceneTree
## Saves a picture of the app for the README, or for checking the layout by eye.
## Needs a real renderer (not --headless). In CI it runs under xvfb:
##     godot --path medical-pro --rendering-driver opengl3 \
##         --script res://tools/capture.gd -- out.png [scene] [width] [height] [picked line]
## scene is flagged (default), complete, cut, long or editor.

const Soap := preload("res://soap_logic.gd")

const CHILD := (
	"Doctor: Tell me what's been happening with Amani.\n"
	+ "Mother: She's had a fever since yesterday, and she keeps pulling her right ear.\n"
	+ "Doctor: Is she eating and drinking?\n"
	+ "Mother: Drinking, yes. Not eating much.\n"
	+ "Doctor: Her temperature is 38.4. The right eardrum is red.\n"
	+ "Doctor: It's a middle ear infection. Give paracetamol for the pain "
	+ "and bring her back in two days."
)
const CHILD_NOTE := (
	"S | Fever since yesterday, pulling at her right ear. History from her mother. | 2\n"
	+ "S | Drinking, but eating little. | 3,4\nO | Temperature 38.4. Right eardrum red. | 5\n"
	+ "A | Middle ear infection, right side. | 5,6\n"
	+ "P | Paracetamol for pain. Review in two days. | 6\nP | No known drug allergies. | -\nEND"
)
const COUGH_NOTE := (
	"S | Dry cough for two weeks, keeping the patient awake at night. | 2\n"
	+ "S | No fever. Temperature has been normal. | 3,4\nO | Lungs clear. | 5\n"
	+ "O | Vital signs: Not documented | -\nA | Cough, likely viral. | 6\n"
	+ "P | Rest, fluids, and honey for the cough. | 6\n"
	+ "P | Expected to last 3 to 4 weeks. Call if it worsens or a fever develops. | 8\nEND"
)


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
	viewport.add_child(app)
	await process_frame

	match scene:
		"editor":
			app.input_field.text = CHILD
		"complete":
			_show(app, Soap.EXAMPLE_TRANSCRIPT, COUGH_NOTE, "STOP")
		"cut":
			_show(app, Soap.EXAMPLE_TRANSCRIPT, COUGH_NOTE.get_slice("P | Exp", 0), "MAX_TOKENS")
		"long":
			var talk := (CHILD + "\n").repeat(5)
			_show(app, talk, CHILD_NOTE.replace("| 6", "| 27"), "STOP")
		_:
			_show(app, CHILD, CHILD_NOTE, "STOP")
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


func _show(app: Control, transcript: String, answer: String, reason: String) -> void:
	var turns := Soap.split_turns(transcript)
	app.show_note(turns, Soap.parse_note(answer, turns.size(), reason))
