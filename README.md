# TELite

A lightweight macOS menu bar text expander, built as a replacement for TextExpander 5.1.7 (Intel-only, now obsolete on Apple Silicon).

Imports your existing TextExpander snippets and runs natively on Apple Silicon.

## Features

- **System-wide expansion** — works in any app: browsers, editors, terminals, Slack, etc.
- **Plain text snippets** with dynamic macros:
  - `%%date:format%%` and bare strftime tokens (`%A %b %e, %Y`) — date/time insertion
  - `%clipboard` — paste clipboard contents
  - `%%snippet:abbrev%%` — nest one snippet inside another
  - `%key:tab%`, `%key:enter%`, `%key:return%`, `%key:esc%` — send keystrokes
- **Fill-in forms** — `%%filltext%%`, `%%fillarea%%`, `%%fillpopup%%` show a floating form before inserting
- **AppleScript snippets** — runs scripts with `on textexpander(abbreviation)` entry point
- **JavaScript snippets** — runs in-process via JavaScriptCore; JXA scripts via `osascript`
- **Import from TextExpander** — reads `.textexpandersettings` and `.textexpanderbackup` bundles directly
- **Menu bar app** — no Dock icon; `⌨` icon gives access to snippets list, import, and enable/disable toggle

## Requirements

- macOS 12 (Monterey) or later
- Apple Silicon or Intel Mac
- Xcode Command Line Tools (`xcode-select --install`)
- Accessibility permission (prompted on first launch)

## Build & Run

```bash
git clone https://github.com/Claire/TELite
cd TELite
make run
```

`make run` builds, assembles the `.app` bundle, signs it ad-hoc, and opens it.

On first launch, macOS will prompt for **Accessibility permission** — required for the keyboard event tap. Grant it in System Settings → Privacy & Security → Accessibility, then relaunch.

## Import your snippets

TELite auto-imports from `~/code/myScripts/TextExpanderConvert` on first launch (the path used during development). To import manually:

1. Click the `⌨` menu bar icon → **Import TextExpander backup…**
2. Select your `.textexpandersettings` or `.textexpanderbackup` bundle

RTF snippets (type 1) are skipped; plain text, AppleScript, and JavaScript snippets are all imported.

## Snippet types supported

| TextExpander type | Supported | Notes |
|---|---|---|
| Plain text | ✅ | Macros, fill-ins, nested snippets |
| RTF / formatted | ❌ | Skipped on import |
| AppleScript | ✅ | Must have `on textexpander(abbreviation)` handler |
| JavaScript | ✅ | JSContext (in-process) or osascript for JXA |

## How it works

TELite installs a system-wide `CGEventTap` at the session level. Every keypress is compared against a rolling buffer of the last N characters (where N is the length of your longest abbreviation). On a match:

1. The trigger key is suppressed
2. A 30 ms settle delay lets the target app's accessibility tree update
3. The Accessibility API (`kAXSelectedTextRangeAttribute` / `kAXSelectedTextAttribute`) selects the preceding abbreviation characters and replaces them with the expansion — no clipboard required for native apps
4. For apps that block AX writes (Chrome, Electron), TELite falls back to Shift+Left selection + Cmd+V paste

## Makefile targets

```
make          # build + assemble TELite.app
make run      # build + assemble + open
make clean    # remove .build/ and TELite.app
```

## Background

TextExpander 5.1.7 is an x86-64 binary — it runs under Rosetta on Apple Silicon but will eventually stop working. TELite was built by reverse-engineering the original app with [REA](https://github.com/morluto/rea) to understand its event tap, AX injection strategy, fill-in form mechanism, macro token format, and snippet XML schema, then reimplementing the core in Swift without the parts no longer needed (sync, menubar search, missed-opportunity reminders, RTF support).
