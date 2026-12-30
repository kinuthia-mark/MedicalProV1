extends SceneTree
## Sends a sample's consultation to Gemini and saves the real answer in the same file.
## Uses the app's own request and reply code. The key is never printed or saved.
##     godot --headless --path medical-pro --script res://tools/record_sample.gd \
##         -- samples/cough.json [max_tokens]

const Soap := preload("res://soap_logic.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var key := Soap.load_api_key(OS.get_environment(Soap.KEY_ENV_VAR))
	if args.is_empty() or key.is_empty():
		_stop("Needs a sample file, and a key where the app looks for it.")
		return
	var path := "res://" + args[0]
	var sample = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not sample is Dictionary or sample.get("transcript", "") == "":
		_stop("No transcript in " + path)
		return
	var limit := int(args[1]) if args.size() > 1 else Soap.MAX_OUTPUT_TOKENS

	var http := HTTPRequest.new()
	http.timeout = Soap.REQUEST_TIMEOUT_SECONDS
	root.add_child(http)
	await process_frame
	var body := Soap.request_body(sample.transcript, "General", limit)
	var err := http.request(
		Soap.request_url(), Soap.request_headers(key), HTTPClient.METHOD_POST, body
	)
	if err != OK:
		_stop("The request could not be sent (code %d)." % err)
		return
	var response: Array = await http.request_completed
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		_stop(Soap.network_error_message(response[0]))
		return
	var data = JSON.parse_string(response[3].get_string_from_utf8())
	if response[1] != 200:
		_stop(Soap.api_error_message(response[1], data))
		return
	var reply := Soap.read_reply(data)
	if reply.answer == "":
		_stop("No note came back. %s %s" % [reply.blocked, reply.finish_reason])
		return

	sample.model = Soap.MODEL
	sample.recorded = Time.get_date_string_from_system()
	sample.note_origin = "AI output"
	if args.size() > 1:
		sample.note_origin += ", length limit lowered to %d" % limit
	sample.finish_reason = reply.finish_reason
	sample.answer = reply.answer
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(sample, "\t", false) + "\n")
	file.close()
	print("Saved %s (%s)\n%s" % [path, reply.finish_reason, reply.answer])
	quit()


func _stop(message: String) -> void:
	printerr(message)
	quit(1)
