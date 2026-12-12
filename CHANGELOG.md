# Changelog

## 1.1.1 — 2026-12-12
- Fixed "Claude Code's usage output changed" with Claude Code 2.1.340, which adds a progress segment (e.g. `43m of 5h`, `day 2 of 7`) before the reset time.
- Usage is now read from Claude Code's JSON output (`--output-format json`) only; plain-text output is never parsed for usage. Claude Code versions without JSON output get an "update Claude Code" message.
- When Claude Code isn't signed in with a subscription, the menu now says no limits are reported instead of "output changed".

## 1.1.0 — 2026-12-02
- Optional sound alert when the session reaches 80% and 95% used (menu toggle).
- Optional menu bar color: yellow at 80%, red at 95% (menu toggle).

## 1.0.1 — 2026-12-02
- Usage checks run Claude Code with `--safe-mode`, so your hooks, MCP servers, plugins and CLAUDE.md no longer load on every refresh. Older CLIs that don't know the flag still work.
- Pinned GitHub Actions to commit SHAs; docs/COMPLIANCE.md rewritten to describe what was verified.

## 1.0.0 — 2026-11-22
- App icon.

## 0.1.0 — 2026-11-15
- Menu-bar usage for the 5-hour session and weekly limits via the local Claude Code CLI.
- Used/remaining toggle, 1/5/10-minute refresh, stale-data marking, backoff on failures.
- 15-second CLI timeout, capped output, no overlapping refreshes.
- Open-at-login toggle.
- Universal (arm64 + x86_64), ad-hoc signed, not notarized.
