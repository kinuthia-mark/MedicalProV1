# Medical-Pro

**[Try it in your browser](https://kinuthia-mark.github.io/MedicalProV1/)** (about 10 MB, no sign-up, made-up patients)

[![CI](https://github.com/kinuthia-mark/MedicalProV1/actions/workflows/ci.yml/badge.svg)](https://github.com/kinuthia-mark/MedicalProV1/actions/workflows/ci.yml)

![A consultation on the left, joined by coloured bands to the four sections of its SOAP note. One line is marked "No source given. Check it."](docs/screenshots/app.png)

Medical-Pro turns a written consultation into a SOAP note (Subjective, Objective, Assessment, Plan) and shows who said each line. It is built with Godot 4 and Google's Gemini API.

- **Pick a line** to light up the part of the consultation it came from.
- **A line with no source is marked**, on screen and in the copied text.
- **An unfinished note can't be copied or saved**, so missing steps don't go unnoticed.

The browser demo shows three recorded Gemini answers, read by the same code as live ones. Each is labelled with its model and date, and with anything changed: one was cut short with a low length limit, and one had a line added by hand to show the warning. Writing new notes needs the desktop app.

## What the source check proves

The app numbers the consultation and asks Gemini to name the lines behind each statement. It then checks that those lines exist. It does **not** check that they support the statement, so a wrong line can still have a source. A clinician must read every note.

## Run it with your own key

1. Install [Godot 4.6](https://godotengine.org/download) and clone this repository.
2. Create a key in [Google AI Studio](https://aistudio.google.com/app/apikey).
3. Set it as `GEMINI_API_KEY`, or save it in `gemini_api_key.txt`. With no key, the app shows the exact folder for that file.
4. Open `medical-pro/` in Godot and press F5.
5. Paste a consultation, choose a visit type and press **Generate note**.

The key stays out of the project, the web build and error messages.

## Limits

- **Not a medical device.** The AI can miss or misword things.
- **Live notes send the consultation to Google.** Don't use real patient details without an agreement that covers it.
- **Nothing is stored** unless you press Save, which writes a plain text file.
- **The browser demo works poorly with screen readers**, because Godot draws the page itself. It does work by keyboard.

## Code and tests

| File in `medical-pro/` | What it does |
|---|---|
| `soap_logic.gd` | Builds the request, reads the answer and checks sources. No screen or network |
| `medical_pro.gd` | The app's states, buttons and network call |
| `src/` | The screen: speech bubbles, section blocks and bands |
| `samples/` | The recorded answers, made with `tools/record_sample.gd` |

108 logic checks and 136 screen checks run without a key or network:

```bash
godot --headless --path medical-pro --script res://tests/run_tests.gd
godot --headless --path medical-pro --script res://tests/run_ui_tests.gd
```

GitHub Actions runs both, along with `gdlint`, `gdformat` and the web build, then publishes the demo from `main`.

## License

MIT, see [LICENSE](LICENSE). The font, Schibsted Grotesk, is under the [Open Font License](medical-pro/fonts/OFL.txt).

Made by [Mark Kinuthia](https://github.com/kinuthia-mark).
