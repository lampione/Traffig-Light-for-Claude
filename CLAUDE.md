# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Traffic Light is a macOS menu-bar app (Swift/Cocoa, no Xcode project — built via
`swiftc` from shell scripts) that shows the live status of Claude Code sessions:

- 🟢 green — all sessions done, ready for the next prompt
- 🟡 yellow — a session is working
- 🔴 red — a session is waiting for input

It installs hooks into `~/.claude/settings.json` that invoke its own bundled
binary (`TrafficLight hook <color>`) on Claude Code lifecycle events. Each hook
invocation writes a small JSON file per session to
`~/Library/Application Support/TrafficLight/sessions/`; the running menu-bar app
watches that directory (via a `DispatchSource` file-system-object watch, plus a
5s fallback timer) and aggregates state across sessions, most-urgent-wins.

## Commands

```sh
./build.sh          # compile + ad-hoc sign + install to /Applications, then launch
./build.sh --here    # compile + sign into ./build only, don't install/launch
./run-tests.sh       # compile and run Logic's unit tests (build/tests)
```

There is no Xcode project/workspace and no Swift Package Manager manifest —
everything is compiled directly with `swiftc`. To run a single test, edit
`Tests.swift` (it's a small hand-rolled runner, not XCTest) or temporarily
comment out other cases, then run `./run-tests.sh`.

Release build (signed + notarized DMG, requires a paid Apple Developer account
and one-time `notarytool` credential setup — see comments at the top of
`release.sh`):

```sh
DEV_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="trafficlight-notary" ./release.sh
```

## Versioning

Single source of truth is the `VERSION` file (semver). `build.sh`/`release.sh`
read it into `CFBundleShortVersionString`/`CFBundleVersion`, and the binary
reports it via `TrafficLight --version`. To cut a release: bump `VERSION`, add
a `CHANGELOG.md` entry, run `./release.sh`, then tag `v<version>`.

## Architecture

The same compiled binary (`main.swift` dispatches on `CommandLine.arguments`)
serves three roles:

- `TrafficLight` — run as the menu-bar GUI app (`TrafficLight.swift`,
  `AppDelegate`).
- `TrafficLight hook <color>` — invoked by Claude Code hooks; reads hook JSON
  from stdin and writes/removes the session's state file (`Hook.swift`,
  `runHook`).
- `TrafficLight install-hooks` / `uninstall-hooks` — (re)writes the hook
  entries in `~/.claude/settings.json` (`HookInstaller.swift`).

File responsibilities:

| File | Purpose |
|------|---------|
| `Logic.swift` | Pure logic, no AppKit: color normalization/aggregation, idle-notification detection, path abbreviation, per-event context strings. Shared by the GUI, the hook writer, and the tests — this is where behavior changes to state/aggregation rules belong. |
| `Hook.swift` | `Paths` (Application Support / sessions dir / `~/.claude/settings.json` locations), process-tree walking to find the owning terminal tty, session file locking, and `runHook`. |
| `HookInstaller.swift` | Declarative `spec` of the 7 hook events Traffic Light manages; idempotent install/uninstall that only ever touches hook entries it recognizes as its own (tagged by `"trafficlight"` in the command string). |
| `TrafficLight.swift` | Menu-bar `AppDelegate`: single-instance guard, relocate-to-`/Applications` prompt, directory watching, session loading/pruning, menu building, terminal-focus AppleScript, sound/blink/login-item toggles. |
| `Tests.swift` | Hand-rolled unit tests for `Logic` (no XCTest). |
| `make-icon.swift` | Generates the app icon (used by `build.sh`). |
| `make-dmg.sh` / `make-dmg-bg.swift` | Builds the styled distribution DMG. |

### Key invariants to preserve when touching this code

- **State resolution ordering.** Hooks fire and complete out of order (each
  hook does a variable-latency `ps` scan before writing). `runHook` stamps
  `eventTime` *before* that scan, and the session-file write is skipped under
  a per-session lock if a newer event has already recorded its result — so a
  late-arriving "red" Notification can't clobber a newer "green"/"yellow".
  Any change to the write path must preserve this "latest event wins, not
  latest writer" rule.
- **Idle vs. real-block notifications.** A Notification saying "waiting for
  your input" is just an idle nudge back to an already-finished session, not
  a genuine block — `Logic.effectiveColor` resolves it to green. Only a
  narrowly-matched idle phrase gets this treatment; anything unrecognized
  stays red so a real permission prompt is never hidden.
- **`HookInstaller` idempotency and ownership.** It must only ever add/remove
  hook entries it recognizes as its own (`isOurs`, matched by `"trafficlight"`
  appearing in the command), and `install()`/`isCurrent()` must stay in sync
  so the app doesn't rewrite `~/.claude/settings.json` on every launch.
- **Sessions dir permissions.** `Paths.ensureSessionsDir()` creates
  `~/Library/Application Support/TrafficLight` (and `sessions/`) as `0700`
  because cached session data includes cwd and truncated prompt/command text.
  Lock files are dot-prefixed so the GUI's directory scan skips them.
- **Binary path stability.** Hooks are installed pointing at
  `Bundle.main.executablePath`, so the app must live at a stable path. This is
  why `AppDelegate.relocateToApplicationsIfNeeded()` exists (offers to move
  itself out of a DMG/Downloads into `/Applications` before doing anything
  else on launch).
</content>
