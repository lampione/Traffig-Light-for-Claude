# Traffic Light

A macOS menu-bar app that shows the live status of your Claude Code sessions as
a traffic light:

- 🟢 **green** — all sessions are done, ready for the next prompt
- 🟡 **yellow** — at least one session is working
- 🔴 **red** — at least one session is waiting for your input

When more than one session is active, the icon shows a count (e.g. `🔴 2`) and
the dropdown lists each session by working folder, with a subtitle describing
what it's currently doing ("Editing App.swift", "Running: npm test", "Waiting
for your input", …). Each row can **focus the terminal** the session runs in or
**reveal the working folder in Finder**.

## Install

1. Download the latest `.zip` from [Releases](../../releases).
2. Unzip it and move **Traffic Light.app** to your **Applications** folder.
3. Open it. Since the app isn't notarized, the first time macOS will warn it's
   from an unidentified developer — right-click the app and choose **Open**
   to launch it anyway.
4. Traffic Light installs its hooks automatically and appears in your menu
   bar. Use **Remove Claude Hooks** from its menu to uninstall them at any
   time.

## How it works

Claude Code fires lifecycle **hooks**; this app installs hooks into
`~/.claude/settings.json` that call its own binary:

```
SessionStart / Stop      -> green
UserPromptSubmit / Pre/PostToolUse -> yellow
Notification             -> red
SessionEnd               -> remove session
```

Each hook writes a small JSON file per session to
`~/Library/Application Support/TrafficLight/sessions/`. The app watches that
directory and aggregates the state (most urgent wins). No external
dependencies — no `jq`, no LaunchAgent. Auto-start is handled by the system via
`SMAppService` ("Start at Login" in the menu).

## Privacy

The per-session JSON cached in Application Support includes the current working
directory, the active tool, and truncated prompt/command text. The directory is
created `0700` (only your user can read it). Nothing leaves your machine.

## Building from source

```sh
./build.sh         # build + install to /Applications (ad-hoc signed)
./run-tests.sh     # run the unit tests
```

© 2026 Matteo Miceli — [squaredem.com](https://squaredem.com)
