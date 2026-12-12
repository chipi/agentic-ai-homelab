# Homelab session handover — 2026-12-12

Handover from the homelab owner session that ran 2026-12-10 to 2026-12-12 (session `1fd9f6db…`). It replaces
[the 2026-12-01 handover](https://github.com/chipi/agentic-ai-homelab/blob/1b486a39a13fe2a08d706697b1da9291da86cfb2/docs/wip/homelab-handover-2026-12-01.md) for what is in flight. Written 2026-12-12 ~00:30Z. Nothing
was running then: no job, no watch, no tunnel; the DGX in `prod`; every repo committed, pushed, CI green.

The session's subject was translation. **Everything about translation now lives in
[chipi/translation-service](https://github.com/chipi/translation-service)** (public; docs site
<https://chipi.github.io/translation-service/>). Start there: its `AGENTS.md`, then `docs/prd/PRD-0001-translation-service.md`
(what is live, the roadmap), `docs/guide/` (how it is used), `docs/adr/` (why it is built so).

## What is live

| Piece | Where | State |
|---|---|---|
| Engine | DGX `vllm-translate` `:8005`, TranslateGemma 12B **FP8**, plain-chat template | production since 2026-12-11 20:03Z; bf16 on standby (`docker-compose.bf16.yml`, chipi/infra) |
| Gateway aliases | mini LiteLLM, `infra/litellm/config.yaml` | `translate` (DGX) -> fallback `translate-cloud` (Qwen4-Max, Alibaba plan); `translate-editor` (Qwen3-30B on the DGX) -> `translate-cloud`; key alias `translation-service` reaches only these three, $5 budget |
| Service | mini `~/translation-service` (compose), `https://translate.tail6d0ed4.ts.net` | MCP `/mcp`, OpenAPI, HTTP; deployed at `0c2a138` (later commits are docs only) |
| Harnesses | Claude Code (user scope, X3 and MacBook), opencode, Open WebUI (tool on `assistant`/Chat + the **Translate** model), LibreChat | wired by `infra/x3/assistant-ui-eval/apply-ui-config.py` and `librechat.yaml` |
| Podcast pipeline | its own no-fallback pass-through `/v1/translate/v1/*` | unchanged; must never gain a fallback |

The service does: source detection, Markdown/text segmentation, units with context in parallel, per-sentence checks,
retries, an optional **glossary** (terminology lines in the engine prompt, checked, misses repaired by the editor),
long-document jobs (240 s wait, then `translation_result`), and a report. Measured: ~60 s per 1,000 words; Open WebUI's
Translate model returns the output verbatim (4/4); glossary terms 8/8.

## Decisions this session (operator)

- FP8 is the engine; full switch, no canary; bf16 stays on standby (RFC-0017 D42b).
- The service in its own public repo (option A); stack FastAPI + MCP SDK; `lingua` approved.
- Fallback through LiteLLM to Qwen4-Max (`translate-cloud`), local first; the podcast route keeps no fallback.
- The glossary is **optional**, passed by callers working on a finite body of text (a site, a book); ad-hoc text
  passes none. The service stores no glossaries. The editor's up-front "consistency" mode is built but **off** (it
  made German worse); consistency will be checked after translation instead.
- Everything translation lives in translation-service: RFC-0016..0018 moved there with their numbers (taken here,
  next homelab RFC is 0019); the two translation WIP notes folded into its PRD and deleted.
- The bake-off: code and score summaries public (`translation-service/bakeoff/`); **data private**
  (`chipi/translation-bakeoff`, data only: datasets, runs, the episode inbox, FLORES+/Europarl, MetricX predictions,
  MetricX code as a submodule). Joined locally by `make bakeoff-link`. Not in git: venvs and ~9 GB of scorer weights.
- No translations flow yet: "nothing is using translations, maybe in a week". Next session goes to the bigger items.

## Next (the operator's call which first)

From the PRD roadmap, the bigger items:

1. **Evaluation as eval-harness goal 3**, including production traffic: every service call is already in Langfuse
   (input, output, tokens, model group, key alias `translation-service`), **but each call is its own trace**; first
   tag calls with the job id (a Langfuse trace or session per job) so a document can be pulled back whole.
2. **Consistency checked after translation** (a name rendered two ways in one document, repaired toward the
   majority form).
3. **Transcripts** as a format; then the **podcast pipeline** moves onto the service (no-fallback alias).
4. Bake-off leftovers: judge validation (D33), MetricX on the hard set, the missing adapter rules, MiLMMT as the next
   candidate; Orrery as a test set (licence check first).

Waiting on traffic (about a week): the first FP8 nightly checked against D42a's figures; a >240 s document seen
followed by Open WebUI's Translate model.

## Gotchas met this session

- **lean-ctx blocks** `python3 -c`/heredoc and direct `evh` calls: write a script file and run it (`make
  bakeoff-validate` wraps evh).
- **Chain commits on the gate's exit code**, not on `| tail`: twice this session a commit went through after a failed
  step (`gitleaks ... | tail -n 1 &&` passes on a leak; a `;` after a failed edit still committed).
- gitleaks in `chipi/translation-bakeoff` uses `.gitleaks.toml` (the pipeline's `content_key` hashes allowlisted,
  `regexTarget = "line"`).
- evh fingerprints the bake-off adapter by code behaviour, not path: the move kept `a41d5c9fdeae`; recorded runs carry
  older ids because the adapter changed after them (2026-12-11 18:37).
- Restarting LiteLLM on the mini costs ~95 s of gateway downtime; `git pull` there, then
  `/usr/local/bin/docker compose restart litellm`.
- Avoid heavy DGX work near the 00:00Z nightly.

## Carried over from the 2026-12-01 handover (still open)

That handover and the 2026-11-26 one are deleted; their history is in git (`git show 1b486a3:docs/wip/homelab-handover-2026-12-01.md`).

- **DGX driver memory:** 5.7-9.1 GiB held with nothing on the GPU, unexplained (`memory <stage>:` lines in the swap
  log). Robotics mode stops the speech services and drops the page cache (0b7d797).
- **archive.ubuntu.com / security.ubuntu.com time out from this LAN** (X3 and mini); the CI runner image uses
  `nl.archive.ubuntu.com` (image 2.338.2-5, fa8fdc6). Switch back when they answer.
- **lean-ctx:** the X3 stays on 3.10.5 (3.12.9 crashed every shell; binary kept at
  `~/.cache/claude-tmp/claude-1000/lc3105/`), auto-update off.
- **Auto-compact at 300,000 tokens:** the 2026-12-05 follow-up was not done: run
  `python3 docs/wip/ctx_sizes.py 2026-12-01T12:00:00`, explain peaks over 300,000, count compactions.
- **flotilla host agents** `x3`, `homelab`, `macbook` at sha-5605d8c: [`recipes/flotilla-host-agents.md`](../recipes/flotilla-host-agents.md).
- **evh-serve:** from the mini, `podcast-evals.tail6d0ed4.ts.net` answers 000 while the X3 gets 302; not looked into.
- **Waiting:** Orrery Web Vitals band on the Hub (after Orrery 0.9.12); Player's cache-warmer statements out of
  "Slowest SQL" (after its release); hardware purchase (RFC-0011 B2, RFC-0012; the OptiPlexes arrived 2026-12-07, see
  [optiplex-rollout](optiplex-rollout.md)); backups steps 4-7 (ADR-0014); a low-credit alert for DeepSeek and Kimi; a
  collector for the dead-call alert.

## WIP notes: what to fold and delete (reviewed 2026-12-12, not done yet)

Only [NEXT_STEPS](NEXT_STEPS.md) (header stale: "2026-11-23") and [optiplex-rollout](optiplex-rollout.md) are live
plans. The rest, per a read-only review against git and the repo, each needing its lasting content folded before
deletion (`README.md`, "Closing a note"):

| Note | Verdict | Fold into, then delete |
|---|---|---|
| `slo-plan.md` | done (RFC-0009 built 2026-11-16) | RFC-0009 or `infra/homelab-home/README.md` (§1 data, §6 decisions); alerts to NEXT_STEPS if wanted |
| `x3-assistant-v1-plan.md` | done (steps 1-2 built) | RFC-0008 (update its stale "Proposed"); step 3 use cases to NEXT_STEPS |
| `x3-assistant-evals.md` | superseded (X3 GPU dead 2026-12-06; chat bake-off in RFC-0013) | goals G1-G8 into RFC-0013 or `docs/reference/x3-chat-model.md` |
| `dgx-plan-2026-12-08.md` | done | lessons into a recipe or history; Run B and the X3 GPU decision to NEXT_STEPS; the OptiPlex ADR still to write |
| `agent-instructions-refactor-plan.md` | done (AGENTS.md now 134 lines) | baseline numbers and the adherence eval into `docs/recipes/agent-instructions-guide.md`; repoint 4 links |
| `fleet-items.md`, `flotilla-items.md` | stale (fleets left 2026-11-16; 14 and 24 open) | the open items to flotilla's own tracker; X3-assistant items to NEXT_STEPS; repoint `docs/fleets.md` |
| `DGX-SPARK-KNOWN-HARDWARE-ISSUE.md` | a standing reference | promote to `docs/reference/` (not delete); repoint links |
| `otel-pipeline-end-to-end.md` | stalled since 2026-10-14 (issue #99) | write `docs/recipes/observability-correlation.md`, or mark stalled in NEXT_STEPS |
| `colima-vcpu-8-to-4-runbook.md`, `tailscale-exit-node-mini.md` | prepared, never run (2026-10-29) | operator: run (move to recipes) or drop |
| `eval-harness-feedback-fleet.md` | running log, 5 items open | keep until the fleet/eval-harness work closes |

## Cleanup done tonight

- Homelab git: only `main` locally. Seven worktrees and the `agentic-ai-homelab-fleet-evals` clone removed; 31
  local branches and 16 remote branches deleted (operator's go). Each was already on main (squash-merged or landed by
  other commits: the hub CI work, infra/second-brain, app-move PR A as #119, the n8n second-brain agent), lives on
  in flotilla (the signal-fleet prompt tweaks), or is obsolete (eval-ollama aliases: the X3 serves no models). The
  only branch left besides `main` is **`optiplex-provision`**: the OptiPlex scripts, not yet run on a box; merge it
  in the rollout session (one trivial conflict in `infra/README.md`; it also changes the X3's live CI-runner scripts,
  so not blind).
- LiteLLM runtime: 35 duplicate DB deployments and 36 idle DB aliases deleted earlier in the session (119 aliases left).
- Build output, caches and scratch removed from the translation repos.
