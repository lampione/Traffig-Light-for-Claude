# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/), and this project adheres to
[Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-06-29

### Added
- Menu-bar traffic light aggregating all Claude Code sessions (red > yellow > green).
- Per-session dropdown with working folder and a live "what it's doing" subtitle.
- Row actions: focus the session's terminal tab and reveal the working folder in Finder.
- Status sounds on aggregate transitions, toggleable and persisted.
- "Start at Login" via `SMAppService`.
- Self-installing Claude Code hooks (no `jq`, no LaunchAgent); install/remove from the menu.
- Atomic per-session state files in Application Support (`0700`), crashed-session pruning.
- Developer ID signing + notarization pipeline (`release.sh`), unit tests (`run-tests.sh`).
- Styled distribution DMG with an Applications shortcut and "drag here" background.
- "Move to Applications?" prompt when launched from a disk image / Downloads.
- One-time notice on first launch when Claude Code isn't installed.
- `--version` flag.
