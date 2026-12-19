# Token management — lean-ctx

**Date:** 2026-06-12 (rewritten 2026-12-19)
**Status:** v0.3 — lean-ctx 3.12.24 in governor mode for Claude Code; RTK manual only
**Reach:** local — runs on the operator's machine; no remote calls

!!! note "Rewritten for the governor setup (2026-12-19)"
    Until 2026-12-19 this recipe described lean-ctx as an MCP server plus a Bash
    rewrite hook. A measurement of three months of transcripts found that setup saved
    nothing measurable, so Claude Code now runs lean-ctx through hooks only. The old
    setup is summarised at the end ([Before 2026-12-19](#before-2026-12-19)).

---

## Why this exists

A typical agent session opens 30-100 files, runs dozens of shell commands and
re-reads the same files. Re-reads of an unchanged file and repeated large command
output are the waste worth cutting. lean-ctx also enforces a shell policy (a command
allowlist, no reads of secret paths) that is worth keeping for its own sake.

What it does not do any more: rewrite what an agent runs, or replace its tools.

---

## What runs today (Claude Code)

Set up by `lean-ctx init --agent claude --mode governor --no-shell-hook`, pinned by
`[governor.pinned]` in `workstation/config/lean-ctx/config.toml`. Agents use the
native Read, Bash, Grep and Glob. lean-ctx works through four hooks:

| Hook | Fires on | Does |
|---|---|---|
| `lean-ctx hook rewrite-enforce` | PreToolUse: Bash, Read, Grep, Glob | The shell allowlist and the secret-path refusals. Rewrites nothing: `cat`, `grep` and `rg` return what they would without lean-ctx. |
| `lean-ctx hook write-guard` | PreToolUse: Write, Edit | Refuses an agent's edit of lean-ctx's config or state and of `~/.claude/settings.json`. No switch turns it off. |
| `lean-ctx hook govern` | PostToolUse, SessionStart, compaction | An identical re-read of an unchanged file becomes an `[unchanged]` stub; large repeated Bash output is collapsed, the full output archived. |
| `lean-ctx hook observe` | SessionEnd, SendMessage | Records the session. |

There is no MCP server for Claude Code, no `ctx_*` tools, no per-prompt policy text
and no Bash rewriting.

### A refused command

A refusal such as "not in the shell allowlist" is permanent for the agent. The
operator adds the executable to `shell_allowlist_extra` in
`workstation/config/lean-ctx/config.toml` and commits it; `install.sh` links that file
to `~/.config/lean-ctx/config.toml`. `lean-ctx allow` cannot write through the symlink.
The setup command, `lean-ctx telemetry` and `systemctl` are also refused from an agent
shell ("can change lean-ctx's own settings"): the operator runs them in their own
terminal.

### Settings that matter

- `shell_allow_inline_scripts = true`: heredocs and `-c`/`-e`/`-p` inline code are
  allowed. They were about 2,800 of 3,954 refusals in three months (operator's choice,
  2026-12-19).
- `shell_timeout_secs = 7200`: 3.12 kills a wrapped command after 2 minutes by default;
  the cap sits at Claude Code's own 2 h bound for background jobs.
- `[telemetry]` is explicitly disabled. 3.12 defaults telemetry on and resets an old
  opt-out unless the preference is explicit.

### Rollback

`~/.local/bin/lean-ctx-3.10.5` (the old binary) and
`~/.claude/settings.json.bak-lc-20261219` (the old hook wiring) restore the hybrid
setup. The root-isolation fix in `workstation/config/lean-ctx/README.md` applies to
that setup only.

---

## opencode and Codex

They still have the lean-ctx MCP server (the hybrid setup) and were not changed on
2026-12-19. `ctx_*` tools are available there but optional. The per-tool rules in
`templates/opencode/rules/lean-ctx.md` apply to those harnesses, not to Claude Code.

---

## RTK

RTK is a Rust CLI that filters shell output. Its Claude Code hook was removed on
2026-07-01 (decision **D-0010**: it competed with lean-ctx's Bash rewrite), and
nothing in the agent loop invokes it. It stays an optional manual tool
(`brew install rtk`; `rtk git status`, `rtk gain`, `rtk proxy <cmd>` for unfiltered
output); see `workstation/setup-new-computer.md`. A different tool also called `rtk`
(Rust Type Kit) exists: if `rtk gain` errors or prints unrelated help, you have the
wrong binary.

---

## Verification

```bash
lean-ctx --version     # 3.12.24
```

In `~/.claude/settings.json` the lean-ctx entries are the four hooks above (`init` writes
them with the binary's absolute path, e.g. `/home/marko/.local/bin/lean-ctx hook govern`)
plus `lean-ctx statusline`, and `~/.claude.json` has no `mcpServers` entry named `lean-ctx`
(both checked on the X3, 2026-12-19). In a session, a
second identical `Read` of an unchanged file returns an `[unchanged]` stub.

Add the per-project cache to `.gitignore` if a project has one:

```
.lean-ctx/
```

---

## Before 2026-12-19

Claude Code ran lean-ctx 3.10.5 in a hybrid setup: the `ctx_*` MCP tools (`ctx_read`,
`ctx_shell`, `ctx_search`) pushed by per-prompt policy text, and a `hook rewrite`
PreToolUse hook that wrapped Bash commands in `lean-ctx -c` and turned `cat`, `head`,
`tail`, `sed -n` and `grep`/`rg` into `lean-ctx read` and `lean-ctx grep`. A worktree
gate (`lean-ctx-rewrite-gate.sh`) and a `LEAN-CTX.md` rule file went with it; both are
deleted.

Why it changed (`docs/wip/lean-ctx-usefulness-2026-12-19.md`): lean-ctx's own savings
figure (495M tokens) was 93% one counter measuring against whole files the commands
never read; the rewritten commands returned identical output except `cat` (lossy) and
`grep`/`rg` (capped at 20 matches); agents used the MCP tools for about 4% of what
entered their context; and 3,954 Bash calls were refused.

---

## What's NOT covered

- Prompt caching at the API layer is a separate mechanism; it composes with this.
- Context compaction is a Claude Code feature; the `govern` hook only adds to it.
- Model quality with and without lean-ctx was not measured (see the usefulness note).

---

## References

- [`workstation/config/lean-ctx/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/workstation/config/lean-ctx/README.md),
  section "Setup since 2026-12-19".
- [`docs/wip/lean-ctx-usefulness-2026-12-19.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/wip/lean-ctx-usefulness-2026-12-19.md):
  the measurement behind the switch.
- [`templates/opencode/rules/lean-ctx.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/templates/opencode/rules/lean-ctx.md):
  tool-preference rules for the harnesses that still have the MCP server.
