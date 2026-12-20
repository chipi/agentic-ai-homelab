# Is lean-ctx still useful? (2026-12-19)

The operator asked whether lean-ctx (3.10.5, on the X3 and, since 2026-12-18, the MBP through the same config) still
earns its place. This note measures what it does to the agents' context, from Claude Code's own transcripts and from
running the same commands with and without it. It does not use lean-ctx's own savings figures as evidence, because
the first finding is that they measure something else.

## Short answer

**No, not in its current setup.** Its measurable token saving is small and partly comes from truncating results; its
largest reported saving is an accounting artifact; and its shell security costs thousands of blocked calls. What it
does that has value is a security policy (no inline interpreters, a command allowlist), which could be kept or
replaced on its own.

## What lean-ctx says it saves

`lean-ctx gain`: 495.1M tokens "saved", "$1,522.76", a 90% rate. 463.4M of it (93%) is one counter, `cli_lines`:
40,735 calls averaging about 12,240 tokens in and 860 out (`~/.local/share/lean-ctx/stats.json`).

`cli_lines` is the rewrite hook turning `sed -n A,Bp FILE`, `head -N FILE` and `tail -N FILE` into
`lean-ctx read FILE -m lines:A-B`. Its baseline is the **whole file**; but `sed -n`/`head`/`tail` never return the
whole file. Measured on `docs/recipes/agent-access.md` (71,826 chars):

| Read | raw command | lean-ctx (as the hook runs it) |
|---|---:|---:|
| lines 1-50 | 3,450 chars | 3,784 chars |
| lines 200-320 | 7,135 | 7,898 |
| lines 700-825 | 7,799 | 8,592 |

The lean-ctx path is about 10% **larger** (it adds line numbers). The 463M is the difference between the whole file
and the lines asked for, which the raw command never read either. Its other counters (`ctx_read` 22.3M,
`ctx_shell` 4.4M) are measured the same way, against lean-ctx's own baseline.

## What actually reaches the context (transcripts)

3,481 transcripts on the X3 (2026-10 to 2026-12-19; 237 main sessions, 3,239 subagents), 554,962 tool results,
about 238M tokens (chars/4):

| Tool | Calls | Share of tool-result tokens |
|---|---:|---:|
| Bash (every call wrapped by lean-ctx's hook) | 355,290 | 74.9% |
| Read (native) | 42,203 | 15.8% |
| lean-ctx MCP tools (ctx_shell, ctx_read, ctx_search, ...) | 31,083 | 4.3% |

Agents use lean-ctx's own tools for about 4% of what enters their context, despite the per-prompt "policy" telling
them to. The hook on Bash is what touches most traffic, so that is where any saving would have to come from.

## The hook on Bash, measured

The `PreToolUse` rewrite hook changes Bash commands before they run:

| Command shape | Rewritten to | Effect, measured |
|---|---|---|
| most commands (`git`, `ls`, `find`, pipes, `cat a \| grep`) | `lean-ctx -c '<cmd>'` | **identical output**: 396 of 396 past read-only commands, re-run both ways in their recorded cwd, byte-identical (163,425 tokens each way); `compression_level = "off"` |
| `sed -n`, `head`, `tail` on one file | `lean-ctx read -m lines:` | the same lines plus line numbers: about 10% larger |
| `cat FILE` | `lean-ctx read FILE` | **lossy**: agent-access.md 825 lines came back as 383, gaps marked `... [lean-ctx: omitted N lines]` |
| `grep PATTERN PATH` (some flags), `rg` | `lean-ctx grep` | flags dropped (`-n`, `-r`); `rg -n DGX docs/recipes`: 97 lines raw, 22 through lean-ctx, **capped at 20 matches, 4 of 23 files scanned**, with a footer saying the counts are a floor |

So the real reduction on Bash is from two lossy paths (`cat`, `rg`/`grep`), and nothing elsewhere. A capped search
that an agent reads as complete is exactly the failure the operator rule 0.16 ("a zero-result search is a fact about
the search") exists for.

## What it costs

- **Blocked calls:** 3,954 Bash results in the transcripts are lean-ctx refusals, each a wasted round trip and a
  rewrite: heredoc into an interpreter 2,286; a command not on the allowlist 613; `-c`/`-p`/`-e` inline code 551; a
  command name in a variable (`$P`, `$PY`, `$J`) 134; `eval`/`source`/`$()` 61; `GIT_EDITOR=`/`PATH=` prefixes 56;
  `case ... esac` it cannot parse 28.
- **Allowlist upkeep:** about 20 commits to `workstation/config/lean-ctx/config.toml` since 2026-08, each unblocking
  a tool (`evh` on 2026-12-18 after it broke a session); `lean-ctx allow` cannot write through the config symlink.
  The MBP had turned the allowlist off ("it blocked rtk and mis-parsed complex commands") until it was re-linked.
- **Injected text:** the SessionStart hook adds about 340 tokens per session (1,402 times) and the
  UserPromptSubmit hook about 54 tokens per prompt (81,637 times): 4.9M tokens in all, plus the MCP server
  instructions in every system prompt. Small, but it pushes agents toward tools they barely use. (lean-ctx's own
  "+3.1K/turn" figure does not match the transcripts.)
- **Surface:** nine Claude Code hooks, about 70 MCP tools in the deferred list, a daemon, and rule-file incidents
  (it rewrote `AGENTS.md`/`CLAUDE.md` blocks on 2026-12-01, now off with `rules_injection = "dedicated"`).

## What has value

- The **shell security policy**: no inline interpreter code, an allowlist, no `PATH=` overrides. The heredoc rule is
  also written into `~/.config/AGENTS.md`-era practice (scripts in the scratchpad, not inline). Whether this is worth
  3,954 refusals is the operator's call; it is the one thing to decide on its own.
- `ctx_read`'s cache of unchanged files was used little: 56 of 1,750 ctx_read answers were "unchanged" stubs.

## Not covered

- Model quality: whether lossy `cat`/`rg` results led an agent to a wrong conclusion is not measured; only that the
  results were cut, and that a footer says so.
- The MBP's transcripts (not reachable from the X3) and other harnesses (opencode, crush): the counts are the X3's
  Claude Code only.
- Prompt-cache effects: chars/4 approximates tokens; cached input is cheap, so a token count overstates cost.
- A controlled A/B of whole sessions with and without lean-ctx (same task, `claude -p`): not run; it spends
  subscription tokens. Sessions grouped by how much they used lean-ctx's tools showed no difference in context size
  (median peak 467k in both the <10% and 10-50% groups), but that grouping is confounded by the work.
- Whether `ctx_read`'s modes (`map`, `signatures`) save context when an agent uses them deliberately: real for
  orientation in a large codebase, but agents here used them 1,750 times in three months.

## Options

1. **Remove lean-ctx** (hooks, MCP server, policy text) and keep the security rules elsewhere, for instance as Claude
   Code permission rules or a small PreToolUse hook that blocks heredoc interpreters.
2. **Keep only the security policy:** drop the rewrite/redirect hooks (no lossy `cat`/`grep`), the MCP tools and the
   per-prompt policy text; keep the shell allowlist.
3. **Keep as is:** the cost stays (blocked calls, allowlist commits) for no measured saving.

Method: scripts in the session scratchpad (`lc_transcripts.py`, `lc_inject.py`, `lc_ab.py`), read-only over
`~/.claude/projects`; the A/B ran only strictly read-only command shapes.

## Decision (2026-12-19)

The operator chose to upgrade and switch: lean-ctx 3.12.24, the governor setup, `shell_allow_inline_scripts = true`,
telemetry explicitly off. What changed and how to roll back: `workstation/config/lean-ctx/README.md`. opencode and
Codex still have the lean-ctx MCP tools (hybrid); not changed.

## Re-measurement (yardstick fixed 2026-12-20, before any governor data)

Script: [`lean_ctx_measure.py`](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/wip/lean_ctx_measure.py), one
method for every window. A session counts by when it **started** (it keeps the hooks it started with; a subagent is
dated by its parent). On 2026-12-20 no session had started since the switch: all 17 active X3 sessions predate it,
so there was no governor data yet.

Baseline, the X3, sessions started 2026-09-19 to 2026-12-19 07:14Z (`--since 2026-09-19T07:14 --until 2026-12-19T07:14`):

| Measure | Baseline |
|---|---|
| sessions (main) / active days | 3,582 (237) / 70 |
| refused by lean-ctx | 4,747: 67.8 per active day, 0.83% of tool results |
| killed by lean-ctx | 11 |
| unchanged stubs | 441, covering 65,254 file lines not re-sent |
| median peak context, main sessions with >=20 tool calls (54) | 467,352 tokens |
| median tokens per tool result, same sessions | 244 |

(Friday's 3,954 refusals came from narrower patterns and window; this table is the baseline from here on.)

**When:** two weeks of work after the operator restarts the sessions (planned 2026-12-20/21), so on or after
**2027-01-04**, and only with at least 20 main sessions of >=20 tool calls in the window
(`--since <restart time>`). The MBP is measured the same way in its own session once it runs the governor setup.

**Reading, proposed before the data** (the operator decides):

- Friction: refusals per active day should fall well below 67.8 (inline scripts are allowed now); kills should be 0.
- Value: what the `govern` hook saves (unchanged stubs and outlines, in file lines) against the window's tool-result
  volume, and whether median peak context moves from 467k.
- If friction falls and the saving is real, keep the governor setup. If the saving stays near zero, lean-ctx is
  worth only its shell policy, and option 2 above (policy only) or option 1 (remove) comes back.

Not covered by this method: answer quality, the prompt cache (chars/4 overstates cost), and other harnesses.
