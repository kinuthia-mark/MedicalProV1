extends RefCounted
## Pure logic for talking to the Gemini API, with no UI and no network calls.
##
## Kept separate from medical_pro.gd so every function can be unit tested
## headless (see tests/run_tests.gd).

# Model and endpoint. Change MODEL to try a different Gemini model.
const MODEL := "gemini-3.1-flash-lite"
const API_URL := "https://generativelanguage.googleapis.com/v1/models/%s:generateContent"

# The API key is never stored in the project. It is read, in this order, from:
#   1. the GEMINI_API_KEY environment variable
#   2. a local file at user://gemini_api_key.txt (outside the project folder)
const KEY_ENV_VAR := "GEMINI_API_KEY"
const KEY_FILE := "user://gemini_api_key.txt"

# Generation settings. Low temperature keeps the note factual and consistent.
const TEMPERATURE := 0.1
# A long note with sources must fit, because a cut-off note cannot be used.
const MAX_OUTPUT_TOKENS := 4000
const REQUEST_TIMEOUT_SECONDS := 60.0

# The first %s is the template's extra guidance, the second the numbered transcript.
# parse_note() reads the answer format described here, so change them together.
const PROMPT := (
	"TASK: Convert the numbered transcript below into a SOAP note.\n"
	+ "FORMAT: Write one short statement per line, as: section | statement | turn numbers\n"
	+ "Use S for Subjective, O for Objective, A for Assessment and P for Plan. Example:\n"
	+ "S | Headache for three days. | 2,4\n"
	+ "O | Vital signs: Not documented | -\n"
	+ "A | Tension headache. | 7\n"
	+ "P | Paracetamol when needed. | 7\n"
	+ "END\n"
	+ "RULES: Only use information that is in the transcript. "
	+ "Do not make it stronger, weaker or more certain than it was said. "
	+ "If the clinician only thinks something, write 'likely'. "
	+ "Anything the patient or family reports goes in S, even a temperature. "
	+ "Only what the clinician measured or observed goes in O. "
	+ "The turn numbers must be the turns that support the statement. "
	+ "If no turn supports it, write - instead of a number. "
	+ "Include every section, in the order S, O, A, P. "
	+ "If a section or detail was not discussed, write 'Not documented' after its name. "
	+ "Write END on its own line when the note is finished. "
	+ "Do not use Markdown, do not ask questions and do not introduce yourself.\n"
	+ "%s\n"
	+ "TRANSCRIPT:\n%s"
)

# Note templates. Each adds guidance for what that kind of visit needs.
const TEMPLATES := {
	"General": "",
	"Paediatrics":
	(
		"FOCUS: The patient is a child. Record age, weight and who gave the history "
		+ "(parent or carer). Note feeding, growth and immunisation status if discussed. "
		+ "Express any doses per kg if the clinician stated them."
	),
	"Mental health":
	(
		"FOCUS: Record mood, sleep, appetite and any risk to self or others in SUBJECTIVE. "
		+ "Put a brief mental state examination in OBJECTIVE. "
		+ "If risk was discussed, state the risk level and the safety plan in PLAN."
	),
	"Follow-up visit":
	(
		"FOCUS: This is a follow-up. Start SUBJECTIVE with the change since the last "
		+ "visit, record adherence to the previous plan, and say in ASSESSMENT whether "
		+ "the condition is improving, stable or worse."
	),
}

const SECTION_NAMES := {"S": "SUBJECTIVE", "O": "OBJECTIVE", "A": "ASSESSMENT", "P": "PLAN"}

const EXAMPLE_TRANSCRIPT := (
	"Doctor: What brings you in today?\n"
	+ "Patient: I've had this cough for two weeks. It's dry, keeps me up at night.\n"
	+ "Doctor: Any fever?\n"
	+ "Patient: No, nothing like that. Temperature's been normal.\n"
	+ "Doctor: Let me listen to your chest. Lungs are clear.\n"
	+ "Doctor: I think this is viral. Rest, fluids, honey for the cough.\n"
	+ "Patient: How long should it last?\n"
	+ "Doctor: Usually 3 to 4 weeks. Call if it gets worse or you develop a fever."
)


## Returns the API key from the environment or the key file, or "".
static func load_api_key(env_value: String, key_file: String = KEY_FILE) -> String:
	var from_env := env_value.strip_edges()
	if not from_env.is_empty():
		return from_env
	if FileAccess.file_exists(key_file):
		return FileAccess.get_file_as_string(key_file).strip_edges()
	return ""


static func request_url() -> String:
	return API_URL % MODEL


## The request headers. The key goes in a header rather than the URL, so it
## never shows up in logs or error messages that print the address.
static func request_headers(api_key: String) -> PackedStringArray:
	return PackedStringArray(["Content-Type: application/json", "x-goog-api-key: " + api_key])


static func build_prompt(transcript: String, template: String = "General") -> String:
	var guidance: String = TEMPLATES.get(template, "")
	var numbered := PackedStringArray()
	for turn in split_turns(transcript):
		var speaker: String = turn.speaker + ": " if turn.speaker != "" else ""
		numbered.append("[%d] %s%s" % [numbered.size() + 1, speaker, turn.text])
	return PROMPT % [guidance, "\n".join(numbered)]


static func request_body(
	transcript: String, template: String = "General", max_tokens: int = MAX_OUTPUT_TOKENS
) -> String:
	var payload := {
		"contents": [{"parts": [{"text": build_prompt(transcript, template)}]}],
		"generationConfig": {"temperature": TEMPERATURE, "maxOutputTokens": max_tokens},
	}
	return JSON.stringify(payload)


## Reads a Gemini response into {answer, finish_reason, blocked}.
## Anything missing or malformed is left as "".
static func read_reply(data) -> Dictionary:
	var reply := {"answer": "", "finish_reason": "", "blocked": ""}
	if not data is Dictionary:
		return reply
	var feedback = data.get("promptFeedback")
	if feedback is Dictionary:
		reply.blocked = str(feedback.get("blockReason", ""))
	var candidates = data.get("candidates")
	if not candidates is Array or candidates.is_empty() or not candidates[0] is Dictionary:
		return reply
	reply.finish_reason = str(candidates[0].get("finishReason", ""))
	var content = candidates[0].get("content")
	if content is Dictionary and content.get("parts") is Array:
		for part in content["parts"]:
			# Thinking models can return their reasoning as separate parts.
			if part is Dictionary and not part.get("thought", false):
				reply.answer += str(part.get("text", ""))
	reply.answer = reply.answer.strip_edges()
	return reply


static func api_error_message(code: int, data) -> String:
	var detail := ""
	if data is Dictionary and data.get("error") is Dictionary:
		detail = str(data["error"].get("message", ""))
	match code:
		400:
			return "Error 400: the request was rejected. %s" % detail
		401, 403:
			return "Error %d: the API key was refused. Check it in Google AI Studio." % code
		404:
			return "Error 404: model '%s' was not found. Check MODEL in soap_logic.gd." % MODEL
		429:
			return "Error 429: rate limit reached. Wait a minute and try again."
		_:
			return ("API error %d. %s" % [code, detail]).strip_edges()


static func network_error_message(result: int) -> String:
	match result:
		HTTPRequest.RESULT_TIMEOUT:
			return "Error: the request timed out after %d seconds." % int(REQUEST_TIMEOUT_SECONDS)
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "Error: could not reach the Gemini API. Check your internet connection."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Error: secure connection failed (TLS handshake)."
		_:
			return "Error: the request failed (result code %d)." % result


## Makes sure a saved note ends in .txt or .md.
static func with_note_extension(path: String) -> String:
	var ext := path.get_extension().to_lower()
	return path if ext in ["txt", "md"] else path + ".txt"


## Splits a consultation into its non-empty lines. Turn 1 is the first entry.
## speaker is "" when a line does not start with a short "Name: ".
static func split_turns(transcript: String) -> Array[Dictionary]:
	var speaker_pattern := RegEx.create_from_string("^(\\p{L}[^:]{0,29}):\\s+(.+)$")
	var turns: Array[Dictionary] = []
	for raw in transcript.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty():
			continue
		var found := speaker_pattern.search(line)
		if found:
			turns.append({"speaker": found.get_string(1), "text": found.get_string(2)})
		else:
			turns.append({"speaker": "", "text": line})
	return turns


## Reads an answer in the "S | statement | 2,4" format, ending with END.
##
## Returns {statements, incomplete}. Each statement is {section, text, sources, state}:
##   "ok"     at least one source exists in the consultation
##   "check"  no usable source, or the line could not be read
##   "none"   "Not documented", which needs no source
## incomplete is "", "stopped" (the AI did not finish) or "missing" (a section is absent).
## A source that exists is not proof that it supports the statement.
static func parse_note(answer: String, turn_count: int, finish_reason: String) -> Dictionary:
	var line_pattern := RegEx.create_from_string("^([SOAP])\\s*\\|\\s*(.*\\S)\\s*\\|([\\d\\s,-]*)$")
	var section_pattern := RegEx.create_from_string("^([SOAP])\\s*\\|\\s*(.*)$")
	var not_documented := RegEx.create_from_string("(?i)^([^,.;]{1,40}: )?not documented\\.?$")
	var statements: Array[Dictionary] = []
	var sections_read := {}
	var section := "S"
	var ended := false
	for raw in answer.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("```"):
			continue
		if line == "END":
			ended = true
			continue
		var text := line
		var sources: Array[int] = []
		var state := "check"
		var found := line_pattern.search(line)
		if found:
			section = found.get_string(1)
			sections_read[section] = true
			text = found.get_string(2)
			if not_documented.search(text):
				state = "none"
			else:
				sources = _read_sources(found.get_string(3), turn_count)
				state = "check" if sources.is_empty() else "ok"
		else:
			# Keep what the AI wrote, but never trust a line that is out of format.
			var partial := section_pattern.search(line)
			if partial:
				section = partial.get_string(1)
				text = partial.get_string(2)
		statements.append({"section": section, "text": text, "sources": sources, "state": state})

	var incomplete := ""
	if finish_reason != "STOP" or not ended:
		incomplete = "stopped"
	elif sections_read.size() < SECTION_NAMES.size():
		incomplete = "missing"
	return {"statements": statements, "incomplete": incomplete}


## Turn numbers from "2,4" or "2-4", sorted, without any that do not exist.
static func _read_sources(column: String, turn_count: int) -> Array[int]:
	var sources: Array[int] = []
	for item in column.split(","):
		var ends := item.split("-")
		var first := ends[0].strip_edges().to_int()
		var last := ends[-1].strip_edges().to_int()
		if first < 1 or last > turn_count:
			continue
		for number in range(first, last + 1):
			if not sources.has(number):
				sources.append(number)
	sources.sort()
	return sources


static func headline(note: Dictionary) -> String:
	if note.incomplete != "":
		return "This note is incomplete."
	var flagged: int = note.statements.filter(func(s): return s.state == "check").size()
	match flagged:
		0:
			return "Every line has a source."
		1:
			return "One line has no source."
		_:
			return "%d lines have no source." % flagged


## The note as plain text for Copy and Save. Flagged lines stay marked.
static func note_as_text(note: Dictionary) -> String:
	var blocks := PackedStringArray()
	for section in SECTION_NAMES:
		var lines := PackedStringArray([SECTION_NAMES[section] + ":"])
		for statement in note.statements:
			if statement.section == section:
				var mark := " [Check: no source]" if statement.state == "check" else ""
				lines.append(statement.text + mark)
		blocks.append("\n".join(lines))
	return "\n\n".join(blocks)
