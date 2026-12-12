# 0011 — ten wip notes folded into the docs

**Date:** 2026-12-12
**Operator:** Marko (chipi)
**Agent:** Claude Opus 5.5, via Claude Code (homelab session)
**Outcome:** the operator asked to move the content of the stale `docs/wip/` notes into proper docs before the next
session. Each note was checked against git and the live repo, its lasting content folded where a reader would look,
its links repointed, and the note deleted or moved (D-0016). Left in `docs/wip/`: `NEXT_STEPS.md`, the 2026-12-12
handover, `optiplex-rollout.md` (live) and `eval-harness-feedback-fleet.md` (a running log). The full text of each
closed note stays in git history (`git log --all -- docs/wip/<name>`), last at
[eee237a](https://github.com/chipi/agentic-ai-homelab/tree/eee237af66f7e9cb8fc525fe68b8700f266b4074/docs/wip).

## What happened to each note

| Note | What it was | How it ended | Lasting parts now in |
|---|---|---|---|
| `slo-plan` | the build plan for service levels (RFC-0009) | built 2026-11-16 | [RFC-0009](../rfc/RFC-0009-service-slos.md), "As built" (data snapshot, decisions, what is open: no alerts or burn rates) |
| `x3-assistant-v1-plan` | the local assistant on the X3, steps 1-3 | steps 1-2 built 2026-11-03/04; step 3 not started; the X3's GPU failed 2026-12-07 | [RFC-0008](../rfc/RFC-0008-x3-local-assistant.md), "As built" and status; step 3 in NEXT_STEPS |
| `x3-assistant-evals` | what to evaluate across the RFC-0008 work | superseded (the chat bake-off is RFC-0013) | [the X3 chat model reference](../reference/x3-chat-model.md), "What to evaluate: goals G1-G8" |
| `dgx-plan-2026-12-08` | the DGX plan and its 2026-12-08/09 evals | done (N, N2, A, F passed; vision on the DGX; FP8 translate live 2026-12-11) | [GPU mode-swap](../recipes/gpu-mode-swap.md), "Lessons (2026-12-08)"; open items (Run B, the X3 GPU decision, an OptiPlex ADR) in NEXT_STEPS |
| `agent-instructions-refactor-plan` | the refactor of the operator's global agent instructions | landed (AGENTS.md 859 to 134 lines, CLAUDE.md 239 to 6) | [the agent instructions guide](../recipes/agent-instructions-guide.md), "The 2026-11 refactor" (numbers, the adherence eval, B6 open) |
| `otel-pipeline-end-to-end` | the telemetry map, its gaps and plan (issue #99) | 4 of 5 done; the promised recipe written | [observability correlation](../recipes/observability-correlation.md) (join keys, walks, open gaps); phases B/C in NEXT_STEPS |
| `fleet-items`, `flotilla-items` | fleet backlogs left behind when the fleets moved to flotilla (2026-11-16) | 34 open fleet items moved; 6 homelab items back | flotilla's [carry-over backlog](https://github.com/chipi/flotilla/blob/main/docs/wip/homelab-carryover-backlog.md); NEXT_STEPS, X3 assistant |
| `DGX-SPARK-KNOWN-HARDWARE-ISSUE` | the DGX hard power-off: evidence, mitigation, RMA path | a standing reference, mitigated not fixed | moved to [reference/dgx-spark-hardware-issue.md](../reference/dgx-spark-hardware-issue.md) |
| `colima-vcpu-8-to-4-runbook`, `tailscale-exit-node-mini` | prepared runbooks, never run | still the operator's call | moved to [recipes/colima-vcpu-resize.md](../recipes/colima-vcpu-resize.md) and [recipes/tailscale-exit-node-mini.md](../recipes/tailscale-exit-node-mini.md), each "prepared, not run" |

## Checks

The strict docs build and `llms.txt` pass after the move; every reference to an old filename was repointed (the
history entries 0007, 0009 and 0010 keep their original wording where it is plain text, and link the notes' last
version where it was a link).
