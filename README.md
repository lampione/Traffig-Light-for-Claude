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

## Build & install

```sh
./build.sh         # build + install to /Applications (ad-hoc signed)
./run-tests.sh     # run the unit tests
```

The app self-installs its hooks on first launch and keeps them pointed at
wherever it lives. Use **Remove Claude Hooks** in the menu to uninstall them.

## Distribution (signed + notarized)

Requires a paid Apple Developer account. See `release.sh` for the one-time
credential setup, then:

```sh
DEV_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="trafficlight-notary" ./release.sh
```

Produces a signed, notarized, stapled `dist/TrafficLight-<version>.dmg` — a
styled disk image with an Applications shortcut and a "drag here" background.

On first launch from a disk image or Downloads, the app offers to move itself to
`/Applications` and relaunch, so its hooks always point at a stable path.

## Versioning

The version lives in a single `VERSION` file (semver). `build.sh` and
`release.sh` read it into `CFBundleShortVersionString`/`CFBundleVersion`, and the
binary reports it via `TrafficLight --version`. To cut a release: bump `VERSION`,
add a `CHANGELOG.md` entry, run `./release.sh`, then tag `v<version>`.

## Privacy

The per-session JSON cached in Application Support includes the current working
directory, the active tool, and truncated prompt/command text. The directory is
created `0700` (only your user can read it). Nothing leaves your machine.

## Files

| File | Purpose |
|------|---------|
| `Logic.swift` | Pure logic: state normalization, aggregation, context strings |
| `Hook.swift` | `hook` subcommand: reads hook JSON, writes the session file |
| `HookInstaller.swift` | Installs/removes hooks in `~/.claude/settings.json` |
| `TrafficLight.swift` | Entry point + menu-bar app |
| `Tests.swift` | Unit tests for `Logic` |
| `make-icon.swift` | Generates the app icon |
| `make-dmg.sh` / `make-dmg-bg.swift` | Builds the styled distribution DMG |
| `build.sh` / `release.sh` / `run-tests.sh` | Build, distribute, test |

© 2026 squaredem — [squaredem.com](https://squaredem.com)
