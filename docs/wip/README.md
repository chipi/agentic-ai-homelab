# WIP — work in progress

Notes for work that is still open: plans, runbooks not yet run, investigations. Everything
here is tracked in git, so it's findable and diffable.

## Files

- `NEXT_STEPS.md` — the live punch list. Read it when picking what to work on next.
- `optiplex-rollout.md` — bringing up the two OptiPlexes (2026-12-07); the provisioning is on branch
  `optiplex-provision`.
- `svc-1-plan.md` — what moves from the Mac mini to `svc-1`, in three waves (proposal, 2026-12-23).
- `lean-ctx-usefulness-2026-12-19.md` — whether lean-ctx still earns its place: what it really does to the
  agents' context (transcripts and a with/without run), what it costs, and options.
- `agent-team-bus-brief.md`: how agents from every harness and account could work as one team (messages and
  claims in flotilla's MCP, Slack as the operator's window), with the advisor's review; for flotilla to assess.
- `staging-envs-brief.md`: staging environments on svc-1 for Close Listening and its sibling projects, each with
  its own rootless engine and capped share; what fits, and what infra decides.
- `x3-maintenance-window.md`: the X3's update-and-reboot window for the fs-verity read errors (#194), step by step,
  with what to stop, how to prove the fix, and the rollback; the operator sets the date.
- `lean_ctx_measure.py` — the lean-ctx numbers for any window of sessions (baseline and the governor re-measurement,
  due on or after 2027-01-04).
- `ctx_sizes.py` — main-session context size per request, for the auto-compact follow-up (open in `NEXT_STEPS.md`).

Ten notes were folded into the docs on 2026-12-12 ([history 0011](../history/0011-wip-notes-folded.md)); the
fleet session's eval-harness log moved to flotilla the same day ([history 0012](../history/0012-fleet-docs-to-flotilla.md)).
The 2026-12-12 homelab handover was closed on 2026-12-19 ([history 0013](../history/0013-homelab-handover-closed.md)).

## Closing a note

A note is closed when its work ships or is dropped (decision D-0016). In the same change:

1. Fold anything someone will need again into the living doc where they'd look for it:
   a recipe, an ADR, a README, flotilla's docs (for fleet material).
2. Move any item still open into `NEXT_STEPS.md`.
3. Repoint every link to the note (`git grep <name>`).
4. Delete the note, and record it in a `docs/history/` entry (what it was, how it ended,
   where its lasting parts went). Its full text stays in git history.

Handovers between sessions count: when the receiving session has acted on one, close it.
A note untouched for a quarter is either still open (say so in `NEXT_STEPS.md`) or closed.

| Lasting content goes to | When |
|---|---|
| `docs/adr/` | the decision is structural and final |
| `docs/rfc/` | it needs a proposal-and-review process first |
| `docs/recipes/` | it is an operational how-to or runbook |
| `docs/reading/` | it is a curated external reading list |
| `docs/history/` | it is the record of how something happened |
| a component's README | it is about that component |

## Convention

- Name notes for their intent, not their date (`optiplex-rollout.md`).
- State the promotion target at the top of each note.
