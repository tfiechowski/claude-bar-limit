# How ClaudeBarLimit uses Claude Code

## Verified (Claude Code 2.1.x, macOS 15, Apple Silicon)
- `claude -p "/usage"` prints `Current session: N% used · [progress, e.g. 43m of 5h ·] resets <time> (<tz>)`, `Current week (all models): …` and per-model weekly lines, in ~4 s.
- It is a **local command**: the stored transcript shows a `local_command` entry and no assistant turn, i.e. no model generation and no quota spent.
- By default the CLI writes a ~5 KB transcript per invocation. ClaudeBarLimit passes `--no-session-persistence`, verified to produce identical output and no file.
- ClaudeBarLimit also passes `--safe-mode` (verified with Claude Code 2.1.334), so the user's hooks, MCP servers, plugins and CLAUDE.md files don't load on each poll. Sign-in works as normal. A test SessionStart hook ran on every poll without the flag and didn't run with it.
- ClaudeBarLimit always passes `--output-format json` (verified with Claude Code 2.1.340). The CLI then returns one JSON result envelope with `is_error`, `subtype`, `local_command: "usage"` and the usage text in `result`. Usage is read only from that envelope, never from plain-text output; a CLI that doesn't support JSON output gets an "update Claude Code" message.
- If an older CLI rejects `--safe-mode` or `--no-session-persistence` as unknown, that flag is dropped and the command is retried, down to plain `claude -p /usage`.

## What the app does not do
- It doesn't read tokens, the keychain, cookies or Claude Code's config files.
- It doesn't call any Anthropic API directly. It only launches the user's own `claude` binary, without a shell.
- It doesn't send prompts to a model.

## Known limitations
- `/usage` output isn't a documented, stable API. If the format changes, the app shows an "output changed" error instead of guessing.
- This is an unofficial tool. Using it is subject to the user's own agreement with Anthropic; see Anthropic's [Consumer Terms](https://www.anthropic.com/legal/consumer-terms) and the [Claude Code docs](https://docs.claude.com/en/docs/claude-code).
- With API-key / Console auth there are no subscription limits to show, and the app says so.
- Not yet tested: Intel hardware, Homebrew upgrade/uninstall on a clean machine.
