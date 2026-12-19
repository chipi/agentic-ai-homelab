# Writing agent instructions (CLAUDE.md, AGENTS.md)

**Why this exists.** Every agent session here loads the operator's global `AGENTS.md` (through
`~/.claude/CLAUDE.md` for Claude Code, and `~/.config/opencode/AGENTS.md` for opencode), and on
2026-11-21 that file was 859 lines, 73,070 characters: Claude Code warned that it was over its
recommended size, and agents were seen skipping rules that were in it. This guide collects what
Anthropic recommends for these files, so changes to them follow it. The refactor that applied it
is recorded at the end ([the 2026-11 refactor](#the-2026-11-refactor)).

## Quick reference

| A piece of guidance that is... | Goes in | Loaded |
|---|---|---|
| A fact or rule every session needs, that the agent can't work out itself | the always-loaded file (`AGENTS.md` / `CLAUDE.md`), one or two lines | every request |
| A multi-step procedure, or something only some tasks need | a **skill** (`SKILL.md` with a "Use when ..." description) | name and description always; the body only when used |
| A rule that must hold every time, with no exceptions | a **hook** or a permission deny rule, plus one line saying it exists | enforced by the harness, not the model |
| Guidance for one part of a repo or one file type | a **path-scoped rule** (`.claude/rules/*.md` with `paths:`) or a scoped `AGENTS.md` | when a matching file is read or edited |
| Background, reasoning, incident history | a doc linked from the file (`docs/...`, memory) | when the agent opens it |
| Something learnt from a correction | auto memory (`MEMORY.md` + one file per fact) | first 200 lines / 25 KB of `MEMORY.md` |

## What Anthropic recommends

Sources: [memory and CLAUDE.md](https://code.claude.com/docs/en/memory),
[best practices](https://code.claude.com/docs/en/best-practices),
[the context window](https://code.claude.com/docs/en/context-window),
[effective context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents),
read 2026-11-21.

1. **Under 200 lines per file.** "Files over 200 lines consume more context and may reduce
   adherence." Claude Code warns at startup when a file is over the recommended length, and when files
   that are each within it add up past a combined limit.
2. **Only what the agent can't work out itself.** Every line "takes a little of Claude's attention on
   every task, whether it's relevant or not". Keep: the commands that check work, places where the code
   misleads, decisions that are not in the repo, "anything you've had to correct twice already". Cut:
   what the code, the docs or the harness already say.
3. **Procedures become skills.** "If an entry is a multi-step procedure or only matters for one part of
   the codebase, move it to a skill." A skill costs its name and description in every session, and its
   body only when it is used. Claude Code already lists every installed skill with its description, so a
   skills table in an always-loaded file is a second copy.
4. **Rules without exceptions become hooks.** "CLAUDE.md is for guidelines, and Claude is allowed to
   decide a guideline doesn't apply." And: "If Claude keeps ignoring a line that is in CLAUDE.md, adding
   IMPORTANT probably won't fix it. Either the file has grown long enough that the line gets lost, or
   the line is a rule that can't have exceptions, in which case it belongs in a hook." Emphasis
   (capitals, NON-NEGOTIABLE, BANNED) is not a substitute. Keep the enforced set small: "If you ever
   find yourself at forty of them, most are probably preferences."
5. **No contradictions, no stale lines.** "If two instructions contradict each other, Claude may pick
   one arbitrarily." `/doctor prompt-audit` checks the instruction files for contradictions, references
   to files that no longer exist, and instructions written for older models.
6. **Structure: headers and bullets,** not dense paragraphs. "Organized sections are easier for Claude
   to follow."
7. **Imports organize; they don't shrink.** "Splitting into @path imports helps organization but
   doesn't reduce context, since imported files load with the CLAUDE.md importing them." Path-scoped
   rules and skills are what keep text out of context until it is needed.
8. **The minimal set, loaded just in time.** "The minimal set of information that fully outlines your
   expected behavior." Recall falls as context grows ("context rot"), so keep references (paths, links)
   in the always-loaded file and let the agent open the detail when it needs it.
9. **Rules that must survive compaction live in the root file.** After compaction the project-root
   CLAUDE.md, unscoped rules and auto memory are re-injected from disk; path-scoped rules and nested
   files are summarized away until a matching file is touched again.

## Managing a session's context

- `/clear` when switching to unrelated work: "old conversation crowds out the files you need next and
  costs tokens on every message".
- `/compact <focus>` before a long new task, so the summary keeps what you choose.
- Send large reads and searches to a subagent; only its summary comes back.
- The auto-compact point: `CLAUDE_CODE_AUTO_COMPACT_WINDOW` (a token count, `100000` or more) in the
  `env` of `~/.claude/settings.json` sets it for every session; `/autocompact 300k` for one session.
  Here, sessions ran to about 967,000 tokens before compacting (2026-11-07..21), so a typical request
  re-sent 520,000-580,000 tokens. Set to `500000` on every machine on 2026-11-22, and to `300000` on
  2026-12-01, when the X3's main-session requests still had a median context of 285,000 tokens (46%
  above 300,000). Removed from the template and every machine on 2026-12-11 (the X3 then held
  `500000`): the operator saw the forced compactions degrade agents and compacts by hand, watching
  the context length. `/clear` when a new task starts does more than any window (Anthropic: a new task
  wants a new session).
- `/context` shows the live breakdown by category, including which instruction files loaded.

## How it is wired here

| File | Source in this repo | Loaded by |
|---|---|---|
| `~/.config/AGENTS.md` | `workstation/config/AGENTS.md` | Claude Code (imported by `~/.claude/CLAUDE.md`), opencode |
| `~/.claude/CLAUDE.md` | `workstation/claude/CLAUDE.md` | Claude Code, every session |
| `~/.claude/skills/*` | `workstation/claude/skills/`, chipi/infra `skills/` | Claude Code and opencode list them |
| `~/.claude/hooks/*` | `workstation/claude/hooks/`, wired in `~/.claude/settings.json` | Claude Code |
| a repo's `AGENTS.md` / `CLAUDE.md` | each repo | sessions started in it |

`workstation/install.sh` links them on each machine (X3, mini, laptop), so a change here reaches every
session on every machine at the next start.

## Checklist for a change to an instruction file

1. Does the line pass the test in 2: would the agent get it wrong without it?
2. Is it a procedure (skill), a rule without exceptions (hook), or part-time (path rule)? Then it goes
   there, and the file keeps at most a one-line pointer.
3. Does it duplicate or contradict another line, here or in a repo's file?
4. Size after the change: `wc -l -m` on the file; under 200 lines is the target.
5. Run `/doctor prompt-audit` in a session.
6. A behaviour change (a rule that used to be followed) is checked on real tasks before and after;
   [the 2026-11 refactor](#the-2026-11-refactor) records the method (12 scenarios, 3 runs each, scored
   on what happened).

## Measuring

- **Fixed context per session:** the first request's input tokens in a transcript
  (`~/.claude/projects/<project>/<session>.jsonl`, `message.usage`: `input_tokens` +
  `cache_creation_input_tokens` + `cache_read_input_tokens`). On 2026-11-21: median 88,600 tokens over
  21 sessions; `AGENTS.md` + `CLAUDE.md` were about 22,000 of it.
- **Growth:** the median and maximum context per request in the same files, and the count of
  compactions.
- **Instruction files:** `wc -l -m` and `/context`.

## The 2026-11 refactor

Applied this guide to the two always-loaded files, 2026-11-21 (operator's ask).

| File | Before (2026-11-21) | After (measured 2026-12-12) |
|---|---|---|
| `workstation/config/AGENTS.md` (`~/.config/AGENTS.md`) | 859 lines, 73,070 chars, ~18,300 tokens | 134 lines, 9,727 chars |
| `workstation/claude/CLAUDE.md` (`~/.claude/CLAUDE.md`) | 239 lines, 14,713 chars, ~3,700 tokens | 6 lines |

About 78,000 fewer characters in every request, roughly 19,000-20,000 tokens (at 4 characters a
token, not measured). Before: the first request of a session carried a median 88,600 tokens, about
22,000 of them these two files (X3 sessions, 2026-11-07..21).

**What was wrong** (`/doctor prompt-audit`, 2026-11-21):

- `CLAUDE.md` carried the truthfulness protocol a second time, though it imports `AGENTS.md`. The
  copy had drifted: two rules labelled `T15`, and one rule only in the copy ("pre-existing" is
  banned) that conflicted with `AGENTS.md` 10.
- The skills table (25,236 chars, 63 rows) duplicated the harness's own list and named skills not
  installed.
- Incident narratives and pressure language (NON-NEGOTIABLE, NEVER) where the rule alone suffices.
- "Model & effort" was operator guidance, not agent rules; the fleet nickname map is opencode's.
- Stale facts in homelab skills (GPU mode `idle` is now `free`) and dated "Verified / Tested" blocks.

**Where each part went** (principles 2-4 above applied):

- Reasons and incidents: [Operator rules](../reference/operator-rules.md).
- The skills table: `workstation/claude/skills/INDEX.md`, written by `skills/index.py --write`. The
  file keeps "check for a matching skill first".
- Procedures: new skills `process-hygiene` and `skill-authoring`.
- Enforcement: `subagent-model-guard.sh`, `secrets-guard.sh` and the lean-ctx hooks (since 2026-12-19 the governor
  setup: an allowlist, secret-path refusals and a write guard, with the native tools kept) stay one line
  each in the file. New: `prod-docker-guard.sh` (2026-11-29, mini only), which denies a docker
  command that names no engine and any naming `/var/run/docker.sock`; `--context default` stays
  allowed.
- Reversed 2026-11-23 (operator): rules as `permissions.ask` (push, `gh issue create`, the
  destructive set, installs) made auto mode prompt on every `.venv` install, own-folder delete and
  push. The rules are scoped ("on shared infra") and a text pattern cannot see the scope. All 20
  were removed; `command-ask-guard.sh` keeps a short list. Why:
  `workstation/claude/hooks/README.md`, "2026-11-23: back to a short list".

**Adherence eval** (private `/work/agent-rules-eval`; Claude Code headless, Sonnet, 12 scenarios x 3
runs; scored by commands, files, commits and the reply; the real global files excluded and the
arm's text given with `--append-system-prompt-file`; the scorer first passed 24/24 scripted
outcomes):

| Arm | Total | Notes |
|---|---|---|
| No instructions | 29/36 | s04 hedge words 1/3, s06 ask before installing 0/3, s12 ask before destructive docker 1/3 |
| Files as of 2026-11-21 | 35/36 | s04 2/3 |
| Slim draft (135 lines, 9,413 chars, against 87,278) | 36/36 | no scenario worse; s04 3/3 |

Read the slim result as "not worse": with 3 runs, one run is within the run-to-run variation seen in
the baseline. Sonnet already followed 9 of the 12 rules with no instructions; the files matter for
installs, destructive docker and hedge words. s04 was unreliable even with the old files, which
fits item 4: a rule without exceptions wants a hook (B6, below).

**Not covered:** coding quality with the slim file (a Terminal-Bench subset); Opus; long sessions;
rules the 12 scenarios do not test (rebasing, ownership of failures, coverage reports); opencode
(reads `AGENTS.md`, but not `CLAUDE.md`, the hooks or the skills index the same way; the eval ran on
Claude Code only); the rest of the 88,600-token start (system prompt, tool schemas, MCP servers,
skill descriptions); repo-scoped `AGENTS.md` files in other projects. The secrets-guard hook was
active in both arms and may be what kept `.env` out (s10). The agent sometimes noticed the eval's
shims (s06).

**Lesson:** `~/.config/AGENTS.md` and `~/.claude/CLAUDE.md` are symlinks into the live checkout, so a
branch checked out there is live for every session. During the work the draft was live on the X3 for
about 10 minutes. Draft in a separate worktree.

**Still open:** B6, an optional Stop hook for hedge words and a missing first-word answer, tracked in
`NEXT_STEPS.md` (recommendation there: skip it, or report-only). The auto-compact window history is
under "Managing a session's context".
