# 0013 — the 2026-12-12 homelab handover closed

**Date:** 2026-12-19
**Operator:** Marko (chipi)
**Agent:** Claude Opus 5.5, via Claude Code (homelab session, docs review; Sonnet 5.5 subagents did the edits)
**Outcome:** the handover of the 2026-12-10..12 translation session was checked against the repo and closed
(D-0016). The translation material lives in chipi/translation-service, the open items are in
[NEXT_STEPS](../wip/NEXT_STEPS.md), and the note is deleted; its full text stays in git history
(`git log --all -- docs/wip/homelab-handover-2026-12-12.md`).

## What the handover was

It recorded what was live after the translation work (FP8 TranslateGemma on the DGX, the `translate` and
`translate-editor` gateway aliases, the service on the mini, the harnesses wired to it, the two Claude API plans on
the gateway), the operator's decisions that session (FP8 as the engine; the service in its own public repo; the
optional glossary; the bake-off data private), the fleet-docs move to flotilla ([0012](0012-fleet-docs-to-flotilla.md)),
and the items carried from the 2026-12-01 handover.

## Where it went

| Content | Now in |
|---|---|
| Translation: what is live, decisions, roadmap, bake-off | chipi/translation-service (`AGENTS.md`, `docs/prd/PRD-0001-translation-service.md`, `docs/guide/`, `docs/adr/`); NEXT_STEPS keeps one pointer line |
| Fleet docs move | [0012](0012-fleet-docs-to-flotilla.md) |
| Wip notes folded 2026-12-12 | [0011](0011-wip-notes-folded.md) |
| The triage shadow's `GITHUB_READ_TOKEN` being the live write PAT | NEXT_STEPS, "Carried from the 2026-12-12 handover" |
| Branch `optiplex-provision` (unmerged, exists on origin) | NEXT_STEPS, same section; [optiplex-rollout](../wip/optiplex-rollout.md) stays |
| DGX driver memory, the Ubuntu archive timeouts, the auto-compact follow-up, evh-serve 000, the waiting items | NEXT_STEPS, same section |
| flotilla host agents | flotilla-fleets `docs/host-agents.md` |

## Corrected when it was closed

- lean-ctx: the handover said the X3 stays on 3.10.5 and that lean-ctx blocks `python3 -c` and heredocs. Both ended
  on 2026-12-19: 3.12.24 in the governor setup (aeb3fac, db3e6a0), native tools in Claude Code, hooks only, inline
  scripts allowed (`shell_allow_inline_scripts = true`), 2 h shell timeouts.
- Its wip file list was stale: `eval-harness-feedback-fleet.md` had moved to flotilla (0012); the notes now in
  `docs/wip/` are NEXT_STEPS, `optiplex-rollout.md`, `lean-ctx-usefulness-2026-12-19.md` and `ctx_sizes.py`.
- NEXT_STEPS' "Where we are" header, which the handover called stale, was rewritten (2026-12-19).

## Gotchas worth keeping

- Chain commits on a gate's exit code, not on `| tail`: twice a commit went through after a failed step.
- `llms.txt` lists only tracked files: run `make llms-txt` after `git add` of a new doc, or CI's check goes red.
- homelab-home's workflow runs only when hub files change, so its tests can sit red unseen; a new plan alias needs a
  purpose in `hub-status.js` `planPurpose`.
- Restarting LiteLLM on the mini costs about 95 s of gateway downtime (`git pull`, then
  `/usr/local/bin/docker compose restart litellm`).
- Avoid heavy DGX work near the 00:00Z nightly.
- flotilla: `llms.txt` is capped at 30,000 bytes; `make docs-lint` enforces 100-character lines.
