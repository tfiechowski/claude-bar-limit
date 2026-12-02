# Changelog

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
