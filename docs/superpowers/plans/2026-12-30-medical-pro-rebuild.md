# Medical-Pro Rebuild Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn Medical-Pro into a medical AI note that a visitor can try in the browser and check line by line.

**Architecture:** The AI answers in a small line format that `soap_logic.gd` turns into a note dictionary. The Godot UI only draws that dictionary. The browser demo is the same project exported to the web; it feeds saved raw AI answers through the same parser, so the demo exercises the real code.

**Tech Stack:** Godot 4.6.3, GDScript, Gemini API (`gemini-3.1-flash-lite`), GitHub Actions, GitHub Pages.

**Spec:** `docs/superpowers/specs/2026-12-30-medical-pro-rebuild-design.md`. The look is `docs/mockups/app.html`; take sizes, colours and wording from it.

## Global Constraints

- No recording, patient storage, accounts, offline AI, installers or note editing.
- No API key in the repository, the web build, logs or error messages. The web build never reads a key or calls Gemini.
- Made-up patients only. Handwritten or edited notes are never presented as AI output.
- Section colours are used only for their sections: S `#ff8463`, O `#74c9f7`, A `#ffd447`, P `#62d9a3`. Background `#0a3436`, dark `#062526`, pale `#e9f5f1`, problem `#b3123f`.
- Font: Schibsted Grotesk (OFL), bundled with its licence.
- Exact copy: "Every line has a source.", "One line has no source.", "This note is incomplete.", "No source given. Check it.", "The AI stopped here. Steps may be missing.", copied mark `[Check: no source]`.
- Every problem is stated in words. Everything works by keyboard.
- Work on branch `rebuild`. Pushing, turning on Pages and merging each need Mark's yes. No Claude credit anywhere.
- `gdlint` and `gdformat --check` pass at every commit.

## Review Focus

1. The AI writes sources as a range (`2-4`): it is read as 2, 3, 4, not dropped. (Task 1)
2. Statement text contains a `|`: the text survives whole. (Task 1)
3. A consultation pasted from Windows, with blank lines and no speaker names: it numbers cleanly and shows as plain bubbles. (Task 1)
4. Cancel is pressed, or the text is edited, just as the reply lands: no note appears. (Task 4)
5. A long consultation (60 turns): both sides scroll together and the bands stay attached. (Task 3)

## Files

| File | Responsibility |
|---|---|
| `medical-pro/soap_logic.gd` | Prompt, reply reading, note rules, copied text. No UI or network |
| `medical-pro/medical_pro.gd` | App states, buttons, network call |
| `medical-pro/src/control.tscn` | Screen layout and theme |
| `medical-pro/src/turn_bubble.gd`, `section_block.gd`, `flow_bands.gd` | One bubble; one S/O/A/P block; the bands |
| `medical-pro/samples/*.json` | Saved raw answers with model and date |
| `medical-pro/tools/record_sample.gd` | Makes a sample from a live run |
| `medical-pro/tests/run_tests.gd`, `run_ui_tests.gd` | Logic tests; screen tests |
| `medical-pro/export_presets.cfg` | Web export settings (remove it from `.gitignore`) |
| `.github/workflows/ci.yml` | Checks, web build, Pages publish |

---

### Task 1: Read an answer into a checked note

**Files:** Modify `medical-pro/soap_logic.gd`, `medical-pro/tests/run_tests.gd`

**Interfaces, produces:**
- `split_turns(transcript: String) -> Array[Dictionary]`: each `{speaker: String, text: String}`; `speaker` is `""` when there is no `Name:` prefix of 30 characters or fewer
- `parse_note(answer: String, turn_count: int, finish_reason: String) -> Dictionary`: `{statements: Array[Dictionary], incomplete: String}`
- A statement is `{section: "S"|"O"|"A"|"P", text: String, sources: Array[int], state: "ok"|"check"|"none"}`
- `incomplete` is `""` or one of `"stopped"`, `"missing"`
- `headline(note: Dictionary) -> String`, `note_as_text(note: Dictionary) -> String`

**Answer format:** `S | statement | 2,4`, one per line, then `END`. A statement with no source uses `-`. Split at the first and last `|`.

- [x] **Step 1: Write failing tests**

```gdscript
const GOOD := "S | Dry cough | 2\nO | Vital signs: Not documented | -\nA | Viral | 6\nP | Rest | 6\nEND"

func _test_parse_note() -> void:
	var note := Soap.parse_note(GOOD, 8, "STOP")
	check(note.incomplete == "", "complete note")
	check(note.statements[0].sources == [2] and note.statements[0].state == "ok", "source read")
	check(note.statements[1].state == "none", "Not documented needs no source")
	check(Soap.headline(note) == "Every line has a source.", "headline when all sourced")

	var ranged := Soap.parse_note(GOOD.replace("Dry cough | 2", "Dry cough | 2-4"), 8, "STOP")
	check(ranged.statements[0].sources == [2, 3, 4], "range is expanded")
	var piped := Soap.parse_note(GOOD.replace("Dry cough", "BP 120|80"), 8, "STOP")
	check(piped.statements[0].text == "BP 120|80", "pipe in the text survives")

	var bad := Soap.parse_note(GOOD.replace("Rest | 6", "Rest | 99"), 8, "STOP")
	check(bad.statements[3].sources == [] and bad.statements[3].state == "check", "unknown source is flagged")
	check(Soap.headline(bad) == "One line has no source.", "headline for one")
	check(Soap.note_as_text(bad).contains("Rest [Check: no source]"), "copied text keeps the mark")

	var odd := Soap.parse_note(GOOD.replace("P | Rest | 6", "P | Rest | 6\nDrink fluids"), 8, "STOP")
	check(odd.statements[4].text == "Drink fluids" and odd.statements[4].state == "check", "unreadable line is kept")
	check(odd.statements[4].section == "P", "unreadable line joins the current section")

	check(Soap.parse_note(GOOD, 8, "MAX_TOKENS").incomplete == "stopped", "length limit")
	check(Soap.parse_note(GOOD, 8, "SAFETY").incomplete == "stopped", "any other reason")
	check(Soap.parse_note(GOOD.replace("\nEND", ""), 8, "STOP").incomplete == "stopped", "no end marker")
	check(Soap.parse_note(GOOD.replace("A | Viral | 6\n", ""), 8, "STOP").incomplete == "missing", "missing section")
	check(Soap.headline(Soap.parse_note(GOOD, 8, "SAFETY")) == "This note is incomplete.", "incomplete headline wins")
	check(Soap.parse_note("", 8, "STOP").statements.is_empty(), "nothing readable")
	var dodgy := Soap.parse_note(GOOD.replace("Viral | 6", "Allergies unclear, not documented | -"), 8, "STOP")
	check(dodgy.statements[2].state == "check", "a claim that only mentions 'not documented' is flagged")

func _test_split_turns() -> void:
	var turns := Soap.split_turns("Doctor: Hi\r\n\r\n  \r\nI have a cough\r\n")
	check(turns.size() == 2, "blank lines are not numbered")
	check(turns[0] == {"speaker": "Doctor", "text": "Hi"}, "speaker split off")
	check(turns[1] == {"speaker": "", "text": "I have a cough"}, "no speaker, no stray carriage return")
```

- [x] **Step 2:** Run `godot --headless --path medical-pro --script res://tests/run_tests.gd`. Expected: fails, `parse_note` not found.
- [x] **Step 3:** Implement the five functions. State `none` applies only when the text is exactly "Not documented" or a label of up to 40 characters without `,` `.` or `;`, then ": Not documented"; case and a final full stop are ignored. For two or more flagged lines the headline is "N lines have no source." Ignore blank lines and Markdown code fences. A line that can't be read before any section goes under S. `note_as_text` writes the four full headings in order.
- [x] **Step 4:** Run the tests. Expected: `0 failed`.
- [x] **Step 5:** Commit "Read AI answers into notes with checked sources".

### Task 2: Ask for sources and read why Gemini stopped

**Files:** Modify `medical-pro/soap_logic.gd`, `medical-pro/tests/run_tests.gd`

**Interfaces:**
- Consumes: `split_turns`
- Produces: `request_body(transcript: String, template: String = "General", max_tokens: int = MAX_OUTPUT_TOKENS) -> String`; `read_reply(data) -> Dictionary` returning `{answer: String, finish_reason: String, blocked: String}`

- [x] **Step 1: Write failing tests:** the prompt contains `[2] Patient: Better.` for the second turn, `END`, the four letters and the template guidance; `max_tokens` reaches `generationConfig.maxOutputTokens`. `read_reply` joins `parts` `"S | a"` and `" | 1"` into `"S | a | 1"`, skips a part with `thought: true`, returns `MAX_TOKENS` from `finishReason`, returns `SAFETY` from `promptFeedback.blockReason` in `blocked`, and returns three empty strings for `null`, `{}`, `{"candidates": ["oops"]}` and `"not json"`.
- [x] **Step 2:** Run the tests. Expected: the new checks fail.
- [x] **Step 3:** Implement. Set `MAX_OUTPUT_TOKENS := 4000`, because sources make answers longer. The prompt keeps today's rules (only what is in the transcript, no questions), and adds: one short statement per line, source numbers must be the turns that support it, use `-` when none does. Remove `extract_text`, `missing_sections` and their tests, which this replaces.
- [x] **Step 4:** Run the tests. Expected: `0 failed`.
- [x] **Step 5:** Commit "Ask Gemini for sources and read its stop reason".

### Task 3: Draw the new screen

**Files:** Create `medical-pro/src/turn_bubble.gd`, `src/section_block.gd`, `src/flow_bands.gd`, `medical-pro/tests/run_ui_tests.gd`, `medical-pro/fonts/`; modify `src/control.tscn`, `project.godot`, `tools/capture.gd`

**Interfaces, produces:**
- `turn_bubble.gd`: `setup(turn: Dictionary, number: int)`, `set_lit(color: Color)`, `clear_lit()`
- `section_block.gd`: `setup(section: String, statements: Array, torn: bool)`, signal `picked(statement_index: int)`, `statement_rect(statement_index: int) -> Rect2` (global)
- `flow_bands.gd`: `links: Array[Dictionary]`, each `{from: Rect2, to: Rect2, color: Color, statement: int}`; `selected: int` (`-1` for none); `static band_points(from: Rect2, to: Rect2) -> PackedVector2Array`
- Scene root: `show_note(turns: Array, note: Dictionary)`, `pick(statement_index: int)`; picking the same line twice clears it

- [x] **Step 1: Write failing UI tests** (headless, instantiate `control.tscn`, wait two frames): four blocks and eight bubbles for the cough example; no band for a flagged or "Not documented" statement; `pick(0)` lights exactly bubble 2, and again lights none; at 375 px wide the blocks come before the bubbles, bands are hidden, and picking shows the source text inside the block; with 60 turns, after scrolling to the end, every band's start is within 1 px of its bubble's right edge; `band_points` starts and ends exactly on the two rectangles.
- [x] **Step 2:** Run `godot --headless --path medical-pro --script res://tests/run_ui_tests.gd`. Expected: fails to load the new scripts.
- [x] **Step 3:** Build the screen to match the mock-up. Use the Compatibility renderer everywhere, a 1280x760 default window, and one scroll area holding both sides and the bands. Below 900 logical px use the stacked layout. On the web set `content_scale_factor` from `DisplayServer.screen_get_scale()`, so phone text isn't tiny. Note lines are `Button`s with a visible focus outline. When several statements share a turn, or several turns a statement, split the edge evenly, as the mock-up does.
- [x] **Step 4:** Add the opening pour (0.9 s, once per note). Skip it in the browser when `prefers-reduced-motion` is set.
- [x] **Step 5:** Copy the font from `Social-intelligence` and add its OFL licence file. Confirm Godot renders weights 500 and 900.
- [x] **Step 6:** Run both test files. Expected: `0 failed`. Render the three states at 1280x760 and 375x812 with `tools/capture.gd` and compare each with the mock-up by eye.
- [x] **Added while building:** the note stays in view while a long consultation scrolls beside it, and picking a line scrolls its source into view.
- [x] **Step 7:** Commit "Redesign the screen around the four note sections".

### Task 4: Keep each note with its own consultation

**Files:** Modify `medical-pro/medical_pro.gd`, `src/control.tscn`, `tests/run_ui_tests.gd`

**Interfaces, produces:** `enum State { EDITING, GENERATING, NOTE }`, `state: State`, `receive(result: int, code: int, body: PackedByteArray)`

| State | Text | Actions |
|---|---|---|
| EDITING | Editable | Load example, template, Generate note |
| GENERATING | Locked | Cancel |
| NOTE | Numbered bubbles | Edit consultation, Save, Copy note |

- [x] **Step 1: Write failing tests:** `receive` in EDITING leaves no note on screen; Cancel returns to EDITING with the text kept; a good reply gives NOTE with Copy and Save on; a `MAX_TOKENS` reply gives NOTE with both disabled; an empty, blocked or non-200 reply returns to EDITING with the text kept and the error shown; "Edit consultation" removes the note; with no key, Generate is disabled and the message shows where to put it.
- [x] **Step 2:** Run the UI tests. Expected: the new checks fail.
- [x] **Step 3:** Implement. The turns sent are stored at request time and the note is drawn from that copy, never from the text box. Cancel calls `cancel_request()`, and `receive` also ignores anything outside GENERATING.
- [x] **Step 4:** Run both test files. Expected: `0 failed`.
- [x] **Step 5:** Commit "Tie every note to the consultation it came from".

### Task 5: Real samples and the browser demo

**Files:** Create `medical-pro/tools/record_sample.gd`, `medical-pro/samples/{cough,child-fever,cut-short}.json`; modify `medical_pro.gd`, both test files

**Interfaces, produces:** sample files `{name, model, recorded, note_origin, transcript, answer, finish_reason}`. `note_origin` is `"AI output"`, `"AI output, length limit lowered to N"` or `"AI output, edited by hand"`, and is shown on screen.

- [x] **Step 1: Write failing tests:** each sample loads, has every field and parses; cough has headline "Every line has a source."; child-fever has at least one `check`; cut-short is `"stopped"`; in demo mode there is no Generate button, `load_api_key` is not called, and the line "Live notes are in the desktop app." shows.
- [x] **Step 2:** Write `record_sample.gd`: `-- samples/<name>.json [max_tokens]` (the file already holds the name and transcript; the tool fills in the rest). It uses the app's own request and reply code and never prints the key.
- [x] **Step 3 (needs Mark):** Mark puts a new Gemini key in the key file himself. Record the three samples using the mock-up's transcripts. If child-fever has no unsourced line after three runs, add "No known drug allergies" by hand and label it as edited.
- [x] **Step 4:** Read each saved note against its transcript, by eye, for wrong sources. Fix the prompt, not the sample, and record again.
- [x] **Step 5:** Build demo mode, on when `OS.has_feature("web")` or `--demo` is passed. In the browser, Save uses `JavaScriptBridge.download_buffer`, because the save window can't reach the visitor's files.
- [x] **Step 6:** Run both test files. Expected: `0 failed`.
- [x] **Step 7:** Commit "Add recorded samples and the browser demo".

### Task 6: Web build in CI

**Files:** Create `medical-pro/export_presets.cfg`; modify `medical-pro/.gitignore`, `.github/workflows/ci.yml`

- [x] **Step 1:** Add a "Web" preset: threads off, `samples/*.json` included, `tests/` and `tools/` excluded.
- [x] **Step 2:** Export locally with `godot --headless --path medical-pro --export-release Web ../build/web/index.html`. Expected: `index.html`, `.wasm` and `.pck` exist. Add `build/` to a root `.gitignore`.
- [x] **Step 3:** Serve `build/web` locally and try it in a browser at 1280x760 and 375x812: all three samples, picking lines, Tab and Enter, Copy, Save downloads a file, no console errors, no requests to Google. Record the download size and time to first screen.
- [x] **Step 4:** In CI, run the UI tests, export the web build, and fail if any built file contains `AIza`. Add a `deploy` job for `main` only, using GitHub's Pages actions.
- [x] **Step 5:** Commit "Build and publish the browser demo".

**Result (30 Dec):** 37.7 MB on disk, 9.6 MB compressed. First screen in Chrome from this laptop: 3.7 s. Contacts only its own site. The browser test found two bugs, both fixed with a test: Copy said "Copied" when the browser had refused, and a swipe that began on a note line did not scroll. Phone checked at 375x812 with a 3x screen and simulated touches, not on a real phone. The CI job has not run yet, because nothing is pushed. Pages must be on, with GitHub Actions as its source, before the merge, or the publish job fails.

### Task 7: README and release

**Files:** Modify `README.md`, `docs/screenshots/app.png`; create `../revamp-workfiles/pr-descriptions/medpro3.md`

- [ ] **Step 1:** Rewrite the README, shorter: demo link and screenshot first, what the source check does and does not prove, how to run it with a key, limits (including screen readers in the browser demo), tests with their real counts.
- [ ] **Step 2:** One live desktop run from a pasted consultation, with a template, Copy and Save.
- [ ] **Step 3:** Run lint, both test files and the web export once more. Review the whole branch diff.
- [ ] **Step 4 (needs Mark):** After his yes, push and open the PR. After a second yes, turn on Pages and merge.
- [ ] **Step 5:** Open the live demo on laptop and phone sizes. Update the profile README entry through its own PR, then the folder README and `Personal/areas/income.md`.
