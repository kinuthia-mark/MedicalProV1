extends SceneTree
## Unit tests for soap_logic.gd. No window and no network needed.
##
## Run from the repository root:
##     godot --headless --path medical-pro --script res://tests/run_tests.gd
## The process exits with code 1 if any check fails.

const Soap := preload("res://soap_logic.gd")

const GOOD := (
	"S | Dry cough | 2\nO | Vital signs: Not documented | -\n" + "A | Viral | 6\nP | Rest | 6\nEND"
)

var _failures := 0
var _checks := 0


func _init() -> void:
	_test_request()
	_test_read_reply()
	_test_error_messages()
	_test_api_key_loading()
	_test_note_extension()
	_test_templates()
	_test_split_turns()
	_test_parse_note()
	_test_flagged_lines()
	_test_incomplete_notes()
	_test_samples()
	print("\n%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok    ", label)
	else:
		_failures += 1
		print("  FAIL  ", label)


func _test_request() -> void:
	print("request")
	var talk := "Doctor: How are you?\n\nPatient: Better.\nStill tired"
	var body: Dictionary = JSON.parse_string(Soap.request_body(talk, "Paediatrics", 50))
	var prompt: String = body["contents"][0]["parts"][0]["text"]
	check(prompt.contains("[1] Doctor: How are you?\n[2] Patient: Better."), "turns are numbered")
	check(prompt.ends_with("[3] Still tired"), "a turn with no speaker is numbered too")
	for line in ["S | ", "O | ", "A | ", "P | "]:
		check(prompt.contains("\n" + line), "prompt shows the format for " + line.left(1))
	check(prompt.contains("END"), "prompt asks for the end marker")
	check(prompt.contains("Do not make it stronger"), "prompt asks for faithful wording")
	check(prompt.contains("Not documented"), "prompt forbids guessing")
	check(prompt.contains("The patient is a child"), "template guidance reaches the prompt")
	check(body["generationConfig"]["maxOutputTokens"] == 50, "token limit can be set")
	check(body["generationConfig"]["temperature"] == Soap.TEMPERATURE, "temperature is set")
	var plain: Dictionary = JSON.parse_string(Soap.request_body(talk))
	check(
		plain["generationConfig"]["maxOutputTokens"] == Soap.MAX_OUTPUT_TOKENS,
		"default token limit"
	)
	check(
		Soap.build_prompt('He said "100%" sure').contains("100%"),
		"percent signs and quotes in the transcript survive"
	)
	var example := Soap.PROMPT.get_slice("Example:\n", 1).get_slice("RULES:", 0)
	var shown := Soap.parse_note(example, 8, "STOP")
	check(shown.incomplete == "", "the example in the prompt is a complete note")
	check(Soap.headline(shown) == "Every line has a source.", "the prompt example has sources")
	var headers := Soap.request_headers("secret-key")
	check(headers.has("x-goog-api-key: secret-key"), "API key is sent as a header")
	check(not Soap.request_url().contains("key="), "API key is never in the URL")
	check(Soap.request_url().contains(Soap.MODEL), "URL uses the configured model")


func _test_read_reply() -> void:
	print("read_reply")
	var parts := [{"text": "thinking", "thought": true}, {"text": "S | a"}, {"text": " | 1"}]
	var data := {"candidates": [{"content": {"parts": parts}, "finishReason": "MAX_TOKENS"}]}
	var reply := Soap.read_reply(data)
	check(reply.answer == "S | a | 1", "parts are joined, thinking is left out")
	check(reply.finish_reason == "MAX_TOKENS", "stop reason is read")
	check(reply.blocked == "", "a normal reply is not blocked")
	var refused := Soap.read_reply({"promptFeedback": {"blockReason": "SAFETY"}})
	check(refused.blocked == "SAFETY" and refused.answer == "", "a blocked request is reported")
	var stopped := Soap.read_reply({"candidates": [{"finishReason": "SAFETY"}]})
	check(stopped.finish_reason == "SAFETY", "stop reason is read when there is no text")

	var nothing := {"answer": "", "finish_reason": "", "blocked": ""}
	var broken := [null, {}, "not json", {"candidates": ["oops"]}, {"candidates": []}]
	broken.append({"candidates": [{"content": {"parts": ["oops", {}]}}], "promptFeedback": "oops"})
	for item in broken:
		check(Soap.read_reply(item) == nothing, "malformed reply is empty: " + str(item))


func _test_error_messages() -> void:
	print("error messages")
	check(Soap.api_error_message(401, null).contains("API key was refused"), "401")
	check(Soap.api_error_message(403, {}).contains("API key was refused"), "403")
	check(Soap.api_error_message(404, null).contains(Soap.MODEL), "404 names the model")
	check(Soap.api_error_message(429, null).contains("rate limit"), "429")
	var detail := {"error": {"message": "Bad field"}}
	check(Soap.api_error_message(400, detail).contains("Bad field"), "400 shows the API's reason")
	check(Soap.api_error_message(500, null) == "API error 500.", "other codes")
	check(Soap.network_error_message(HTTPRequest.RESULT_TIMEOUT).contains("timed out"), "timeout")
	check(
		Soap.network_error_message(HTTPRequest.RESULT_CANT_RESOLVE).contains("internet"),
		"no internet"
	)


func _test_api_key_loading() -> void:
	print("api key")
	var path := "user://test_key.txt"
	check(Soap.load_api_key("  env-key \n", path) == "env-key", "environment variable wins")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(Soap.load_api_key("", path) == "", "nothing set gives an empty key")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("file-key\n")
	f.close()
	check(Soap.load_api_key("", path) == "file-key", "key file is used when env is empty")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_note_extension() -> void:
	print("save path")
	check(Soap.with_note_extension("/tmp/note") == "/tmp/note.txt", "adds .txt")
	check(Soap.with_note_extension("/tmp/note.md") == "/tmp/note.md", "keeps .md")
	check(Soap.with_note_extension("/tmp/note.TXT") == "/tmp/note.TXT", "keeps .TXT")


func _test_templates() -> void:
	print("templates")
	var general := Soap.build_prompt("Doctor: Hi")
	check(not general.contains("FOCUS:"), "General adds no extra guidance")
	check(general.ends_with("[1] Doctor: Hi"), "transcript still ends the prompt")
	var paeds := Soap.build_prompt("Doctor: Hi", "Paediatrics")
	check(paeds.contains("The patient is a child"), "Paediatrics guidance is included")
	check(Soap.build_prompt("x", "Mental health").contains("safety plan"), "Mental health guidance")
	check(Soap.build_prompt("x", "Follow-up visit").contains("adherence"), "Follow-up guidance")
	check(Soap.build_prompt("x", "Unknown") == Soap.build_prompt("x"), "unknown template = General")
	check(Soap.TEMPLATES.has("General"), "General template exists")


func _test_split_turns() -> void:
	print("split_turns")
	var turns := Soap.split_turns("Doctor: Hi\r\n\r\n  \r\nI have a cough\r\n")
	check(turns.size() == 2, "blank lines are not numbered")
	check(turns[0] == {"speaker": "Doctor", "text": "Hi"}, "speaker split off")
	check(turns[1] == {"speaker": "", "text": "I have a cough"}, "no speaker, no carriage return")
	check(Soap.split_turns("Seen at 10:30 today")[0].speaker == "", "a time is not a speaker")
	check(Soap.split_turns(" \n ").is_empty(), "an empty consultation has no turns")


func _test_parse_note() -> void:
	print("parse_note")
	var note := Soap.parse_note(GOOD, 8, "STOP")
	check(note.incomplete == "", "complete note")
	check(note.statements.size() == 4, "END is not a statement")
	check(note.statements[0].sources == [2] and note.statements[0].state == "ok", "source read")
	check(note.statements[1].state == "none", "Not documented needs no source")
	check(Soap.headline(note) == "Every line has a source.", "headline when all sourced")
	check(
		(
			Soap.note_as_text(note)
			== (
				"SUBJECTIVE:\nDry cough\n\nOBJECTIVE:\nVital signs: Not documented\n\n"
				+ "ASSESSMENT:\nViral\n\nPLAN:\nRest"
			)
		),
		"copied text has the four headings in order"
	)

	var ranged := Soap.parse_note(GOOD.replace("Dry cough | 2", "Dry cough | 2-4, 2"), 8, "STOP")
	check(ranged.statements[0].sources == [2, 3, 4], "range is expanded, repeats removed")
	var piped := Soap.parse_note(GOOD.replace("Dry cough", "BP 120|80"), 8, "STOP")
	check(piped.statements[0].text == "BP 120|80", "pipe in the text survives")
	var fenced := Soap.parse_note("```\n" + GOOD + "\n```", 8, "STOP")
	check(fenced == note, "code fences and blank lines are ignored")


func _test_flagged_lines() -> void:
	print("flagged lines")
	var bad := Soap.parse_note(GOOD.replace("Rest | 6", "Rest | 99"), 8, "STOP")
	check(bad.statements[3].sources == [], "a source that does not exist is dropped")
	check(bad.statements[3].state == "check", "a line left with no source is flagged")
	check(Soap.headline(bad) == "One line has no source.", "headline for one")
	check(Soap.note_as_text(bad).contains("Rest [Check: no source]"), "copied text keeps the mark")

	var two := Soap.parse_note(GOOD.replace("| 6", "| -"), 8, "STOP")
	check(Soap.headline(two) == "2 lines have no source.", "headline for two")
	var wide := Soap.parse_note(GOOD.replace("Rest | 6", "Rest | 6-99"), 8, "STOP")
	check(wide.statements[3].state == "check", "a range past the last turn is not trusted")
	var part := Soap.parse_note(GOOD.replace("Rest | 6", "Rest | 6, 99"), 8, "STOP")
	check(part.statements[3].sources == [6], "real sources are kept beside a false one")

	var odd := Soap.parse_note(GOOD.replace("Rest | 6", "Rest | 6\nDrink fluids"), 8, "STOP")
	check(odd.statements[4].text == "Drink fluids", "unreadable line is kept")
	check(odd.statements[4].state == "check", "unreadable line is flagged")
	check(odd.statements[4].section == "P", "unreadable line joins the current section")
	var unsourced := Soap.parse_note(GOOD.replace("Rest | 6", "Rest"), 8, "STOP")
	check(unsourced.statements[3].text == "Rest", "a missing source column keeps the text")
	check(unsourced.statements[3].state == "check", "a missing source column is flagged")
	var dodgy := Soap.parse_note(
		GOOD.replace("Viral | 6", "Allergies unclear, not documented | -"), 8, "STOP"
	)
	check(dodgy.statements[2].state == "check", "a claim that mentions 'not documented' is flagged")


func _test_incomplete_notes() -> void:
	print("incomplete notes")
	var cut := Soap.parse_note(GOOD, 8, "MAX_TOKENS")
	check(cut.incomplete == "stopped", "length limit")
	check(Soap.headline(cut) == "This note is incomplete.", "incomplete headline wins")
	check(Soap.parse_note(GOOD, 8, "SAFETY").incomplete == "stopped", "any other reason")
	check(
		Soap.parse_note(GOOD.replace("\nEND", ""), 8, "STOP").incomplete == "stopped",
		"no end marker"
	)
	check(
		Soap.parse_note(GOOD.replace("A | Viral | 6\n", ""), 8, "STOP").incomplete == "missing",
		"missing section"
	)
	check(
		Soap.parse_note(GOOD.replace("S |", "?"), 8, "STOP").incomplete == "missing",
		"an unreadable line does not count as a section"
	)
	var empty := Soap.parse_note("", 8, "STOP")
	check(empty.statements.is_empty() and empty.incomplete == "stopped", "nothing readable")


func _test_samples() -> void:
	print("recorded samples")
	var notes := {}
	for name in ["cough", "child-fever", "cut-short"]:
		var text := FileAccess.get_file_as_string("res://samples/%s.json" % name)
		var sample: Dictionary = JSON.parse_string(text)
		for field in ["name", "transcript", "model", "recorded", "note_origin", "answer"]:
			check(sample.get(field, "") != "", "%s has its %s" % [name, field])
		check(sample.note_origin.begins_with("AI output"), name + " says how it was made")
		var turns := Soap.split_turns(sample.transcript).size()
		notes[name] = Soap.parse_note(sample.answer, turns, sample.finish_reason)
	check(Soap.headline(notes["cough"]) == "Every line has a source.", "cough is fully sourced")
	var states: Array = notes["child-fever"].statements.map(func(line): return line.state)
	check(states.has("check"), "child-fever has a line to check")
	check(notes["child-fever"].incomplete == "", "child-fever is complete")
	check(notes["cut-short"].incomplete == "stopped", "cut-short was stopped")
