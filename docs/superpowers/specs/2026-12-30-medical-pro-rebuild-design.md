# Medical-Pro rebuild: design

Status: direction approved by Mark on 30 December 2026. This document and the mock-up (`docs/mockups/app.html`) are waiting for his approval.

## Intent

Mark is redoing his repositories so his GitHub profile looks the way he wants, and cutting down to fewer, better things. Medical-Pro overlaps with his final-year project, which already records, works offline and encrypts. It needs its own reason to exist: **a medical AI note you can try in the browser and check line by line.**

It also has to be honest about bad output. Today:

- A note cut off at the length limit still says "Note ready" if all four headings are present, because the reason Gemini stopped is never read.
- The transcript can be cleared or replaced while a note is being generated, so a note can appear beside the wrong transcript.

## Goals

- A visitor opens a link and understands the idea without installing anything or having a key.
- Every statement in a note points to the part of the consultation it came from, or is marked for checking.
- An incomplete note can't be copied or saved.
- A note is only ever shown beside the transcript that produced it.

## Non-goals

- Recording, speech-to-text, offline AI, patient storage, accounts: the final-year project covers these
- Live generation in the browser demo
- Installers or downloadable builds
- Editing the note inside the app

## Anti-goals

- Suggesting that a highlighted source proves a line is correct
- Passing off handwritten notes as AI output
- Asking a visitor to type an API key into a web page
- Any real patient data

## Approaches

1. **Keep Godot, add sources, export the same project to the web (chosen).** One codebase for desktop and demo. Trade-off: the first load is heavier than a normal web page.
2. **Fix the two bugs only.** Cheapest, but still nobody can try it.
3. **Point the repository to the final-year project.** Least to maintain, but leaves nothing to try quickly.

## What people see

**Two areas.** The consultation on the left, as numbered turns. The note on the right, under Subjective, Objective, Assessment and Plan. On narrow screens the note comes first, and the source appears under the line you select.

**Selecting a note line** highlights its turns in yellow and draws a yellow band joining the two. The first line with a source is selected when a note opens, so the idea is visible without a click.

| Note state | Shown as | Copy and Save |
|---|---|---|
| Every line has a source | "Every line has a source" | On |
| Some lines have none | "2 lines to check"; each is marked "Check this: no source in the consultation" | On; the copied text keeps a "[Check: no source]" mark on those lines |
| Cut off, or a section is missing | "Incomplete note", with the reason | Off |

"Not documented" lines need no source and aren't flagged.

**Desktop app:** paste a consultation, choose a template, press Generate note. The text then becomes numbered, read-only turns. "Edit consultation" unlocks it and removes the note. While generating, the only action is Cancel. The four existing templates stay.

**Browser demo:** opens on the first sample. Three samples, all made-up patients: a complete note, one with a line to check, and one cut short. No Generate button; a line says live notes are in the desktop app.

**Look:** ballpoint-blue headings and actions, highlighter yellow for sources only, dark pink for problems, white note on a blue-grey background. Atkinson Hyperlegible, a free typeface designed for low vision, bundled with the app. Problems are always written in words, never shown by colour alone. Everything works by keyboard.

## How it works

1. The app numbers the non-empty lines of the consultation and sends them with the instruction.
2. The AI answers with one statement per line, giving its section, its text and its source line numbers, then an end marker. The exact format is the builder's call.
3. The app reads the answer and the reason Gemini stopped. All text parts are joined, not only the first.

Rules, kept in `soap_logic.gd` and tested without a window or network:

- A source number that doesn't exist is dropped. A statement left with none is marked for checking.
- An answer line that can't be read is shown and marked for checking, never silently dropped.
- The note is incomplete if Gemini stopped for any reason other than finishing normally, the end marker is missing, or a section is missing.
- An answer with no readable statement shows an error, not a note.

The app checks that a source exists, not that it supports the statement. The README and the app both say a clinician must check the note.

## Sample notes

- Saved from real runs of the app, with the model name and date recorded in the repository.
- The cut-short sample comes from a real run with a low length limit, and says so.
- If no real run produces a line without a source, that sample is edited by hand and labelled as edited.
- Mark adds a new Gemini key himself. It is never committed, and never included in the web build.

## Publishing

GitHub Actions exports the web build and publishes it to GitHub Pages from `main`. Turning on Pages, pushing and merging each need Mark's yes. The README is rewritten around the demo link, and the screenshot and profile entry are updated to match.

## Checks

- Unit tests for numbering, reading answers, flags, every incomplete case and copied text
- A test that a late reply can't attach a note to a changed consultation
- Existing lint, import and screenshot checks still pass
- Before merging: the web build tried in a real browser at laptop and phone sizes, and one live desktop run

## Risks

- The AI may not always follow the format. Unreadable lines are flagged, and live runs decide whether the instruction needs work.
- Godot draws the page itself, so the browser demo will work poorly with screen readers. The README should say so.
- If the demo is too slow on a phone, the README leads with a short recording and keeps the link.
