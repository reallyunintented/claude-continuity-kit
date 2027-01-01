# Changelog

All notable changes to claude-continuity-kit (previously claude-memory-kit). Format loosely based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Semver-ish: pre-1.0, minor bumps for new features, patches for fixes.

## [0.5.0] — 2027-01-01

### Fixed
- **The reminders never reached Claude.** All three hooks wrote to stderr, which Claude Code does not show to Claude when a hook exits 0. The `SessionStart` hooks now use stdout and `memory-guard.sh` returns `additionalContext`. The old tests missed this because they merged both streams.
- A snapshot could overwrite a deliberate handoff named after the branch, or hide an older one by being newer. Snapshots now have their own file per directory.
- Snapshots no longer surface in other projects.
- Git info was missing from snapshots taken on a detached HEAD.
- `handoff-surface.sh` used GNU-only `find -printf` and stayed silent on macOS.
- `writing-memory` had no frontmatter, so Claude saw no description of when to use it.

### Changed
- The `memory-guard` checklist asks Claude to check the entry it just wrote, because that is when Claude reads it.

**Upgrading:** run `./install.sh` again. `settings.json` needs no changes.

## [0.4.0] — 2026-04-24

### Added
- **`hooks/session-snapshot.sh`** — `SessionEnd` hook that automatically writes a git-state snapshot to `~/.claude/plans/handoff-YYYY-MM-DD-<branch>.md` on every session exit. Captures branch, uncommitted changes, last five commits, and plans on disk. Skips silently if a `/handoff` was written in the last 30 minutes so deliberate handoffs are never overwritten by the shallow fallback.
- **"Using the handoff half" section in README** — documents autopilot mode (install and forget), deliberate mode (`/handoff` at close-points), hybrid mode (both), and what to do when a handoff surfaces. Clarifies what the snapshot covers and what it does not.
- Test coverage for `session-snapshot.sh` in `test.sh` (4 new scenarios: writes on clean exit, includes git info, skips when fresh handoff exists, no stderr output). Total: 14 scenarios.

### Changed
- `settings.snippet.json` — adds `SessionEnd` hook registration for `session-snapshot.sh`.
- `install.sh` — copies `session-snapshot.sh` and makes it executable.
- `README.md` — install commands (Options B and C) updated to include `session-snapshot.sh`; uninstall updated; verify count updated to 14; caveats section adds snapshot-vs-handoff distinction.

## [0.3.0] — 2026-04-24

### Added
- **Handoff half** — new independent set of levers for session-close discipline:
  - `skills/writing-handoff/SKILL.md` — structured checklist for what a handoff must contain.
  - `hooks/handoff-surface.sh` — `SessionStart` hook that emits the newest `~/.claude/plans/handoff-*.md` (within `HANDOFF_MAX_AGE_DAYS`, default 14) as additional context so pending handoffs survive into the next session.
  - `commands/handoff.md` — `/handoff` slash command for manual invocation at a close-point.
  - `claude-md.snippet.md` now includes a `# Handoff Discipline` section covering trigger phrases, what the handoff must contain, and where it lives.
- Test coverage for `handoff-surface.sh` in `test.sh` (5 new scenarios: fresh surfaces, missing plans dir silent, empty plans dir silent, stale mtime silent, unrelated files ignored).

### Changed
- **Repo renamed** from `claude-memory-kit` to `claude-continuity-kit`. Scope broadened from memory-only to memory + handoff, both framed as continuity problems (state not surviving the gap between sessions). GitHub redirects the old URL.
- `README.md` — full rewrite covering both halves, the continuity framing, install options for full/memory-only/handoff-only, and updated end-to-end verification steps.
- `settings.snippet.json` — adds a second `SessionStart` entry for `handoff-surface.sh` alongside the existing `session-reminder.sh`.
- `install.sh` — installs both halves, creates `~/.claude/plans/`, prints combined merge instructions.
- `.github/workflows/test.yml` — chmod all three hooks before running tests.
- Hook comment headers updated to reference `claude-continuity-kit`.

### Removed
- Nothing functional removed. The `claude-memory-kit` name and URL still redirect via GitHub.

## [0.2.0] — 2026-04-23

### Added
- `SessionStart` hook (`hooks/session-reminder.sh`) — prints a brief memory-discipline reminder when a new Claude Code session begins. Front-loads the rules instead of waiting for the first memory-write event to trigger a reminder mid-action.
- `/verify` slash command (`commands/verify.md`) — a shorter alternative to typing `verify first` at the start of a turn. Drop into `~/.claude/commands/verify.md` to enable per-user.
- `CHANGELOG.md` (this file).
- Test coverage for `session-reminder.sh` in `test.sh` (now 5 scenarios instead of 4).

### Changed
- `settings.snippet.json` now includes a `SessionStart` hook registration alongside the existing `PreToolUse` entry.
- `install.sh` copies both hooks and prints updated merge instructions.
- `README.md` documents the new pieces.

## [0.1] — 2026-04-23

### Added
- Initial release.
- Shortcut rule (`claude-md.snippet.md`) documenting `verify first` / `source please` as a per-turn override in `CLAUDE.md`.
- `writing-memory` skill (`skills/writing-memory/SKILL.md`) with a pre-write verification checklist.
- `memory-guard.sh` — a non-blocking `PreToolUse` hook that fires on `Write`/`Edit` to `~/.claude/projects/*/memory/` paths and emits a checklist reminder to stderr.
- `install.sh` and `test.sh`.
- GitHub Actions CI workflow (`.github/workflows/test.yml`) running the test suite on push and PR.

[0.4.0]: https://github.com/reallyunintented/claude-continuity-kit/releases/tag/v0.4.0
[0.3.0]: https://github.com/reallyunintented/claude-continuity-kit/releases/tag/v0.3.0
[0.2.0]: https://github.com/reallyunintented/claude-continuity-kit/releases/tag/v0.2.0
[0.1]: https://github.com/reallyunintented/claude-continuity-kit/releases/tag/v0.1
