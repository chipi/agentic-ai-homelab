# Translation engine: the working plan

**Status:** live checklist, opened 2026-12-11 so no step is dropped. The design and every decision are in
[RFC-0017](../rfc/RFC-0017-translation-bakeoff-stage2.md) (the bake-off, D1-D44) and
[RFC-0018](../rfc/RFC-0018-translation-service.md) (the service); this note only tracks what is done, running and
next. Work: [chipi/translation-bakeoff](https://github.com/chipi/translation-bakeoff) (private). Strike items when
done (`- [x] ~~text~~ — note (date)`); close the note when the engine has run in prod and RFC-0018's service ships
(`wip/README.md`, "Closing a note").

The engine is the operator's **universal translation engine** (D38): the podcasts are its first use case, the service
for other agents' harnesses (RFC-0018) its second; Orrery and the chat follow.

## Open decisions (the operator)

- [x] ~~The CometKiwi margin~~ — 0.0027 (D40, 2026-12-11)
- [x] ~~DeepL's quota~~ — no paid quota; DeepL stays a reference point (D43, 2026-12-11)
- [x] ~~The document-context measure~~ — MetricX over 2-3-unit windows, descriptive; term consistency and the
  validated judge decide (D41, 2026-12-11)
- [x] ~~A DGX window for the whole episodes~~ — one window, FP8 + LMT-60 + MiLMMT, FP8's memory measured (D42);
  requested from infra 2026-12-11, the operator's priority one
- [ ] The candidates' weights on the DGX (MiLMMT 23 GB, LMT-60 16 GB in `/opt/llm-models/huggingface`): keep until
  the decision, then remove (infra cannot write there; the operator's login can).
- [ ] Which cloud model serves `translate-cloud`, with its cost (RFC-0018 §7) — decided when the service is built
  (D44).

## 1. Finish the measurements (stage 2)

- [x] ~~`tr_episodes_v3`, 292 units, on TranslateGemma, LMT-60, MiLMMT, qwen4-max, deepseek; DeepL 273~~ — 2026-12-10
- [x] ~~CometKiwi, MetricX QE, paired non-inferiority, the noise floor~~ — 2026-12-11
- [x] ~~`tr_hard_v1`, 133 units, on all six arms~~ — 2026-12-11
- [x] ~~The advisor's review, both RFCs updated (§14, D27-D39)~~ — 2026-12-11
- [x] ~~**TranslateGemma FP8** (D27) on v3 and the hard set~~ — 2026-12-11: rules .9966 / .9925 (one Italian unit,
  twice), Kiwi .8236 vs .8247, MetricX 4.11 vs 4.12, paired lower95 -0.0027: on the line (D40)
- [x] ~~**TranslateGemma on the packed FLORES and Europarl sets**, paired against LMT-60~~ — 2026-12-11: FLORES COMET
  -0.0009 for LMT-60 (148/150), Europarl -0.0033 (125/175); TG merged lines in 26 of 300 Europarl units
- [x] ~~CometKiwi on the hard set (all arms) and TranslateGemma FP8; paired tests~~ — 2026-12-11
- [x] ~~**The D42 window:** TranslateGemma FP8, LMT-60, MiLMMT on `tr_episodes_whole_v1`~~ — 2026-12-11 (D42a): all
  three pass at 0.0027; MiLMMT +0.0058, LMT-60 +0.0028, FP8 -0.0003 against production; FP8's weights 12.46 GiB
- [ ] MetricX over 2-3-unit windows on the four whole-episode arms (D41, descriptive)
- [ ] The judge's validation (D33), then the judge on the whole episodes
- [ ] MetricX on the hard set (all arms)
- [ ] Read deepseek's line-count failures unit by unit (RFC-0017 "Not covered")
- [ ] The rules still missing from the adapter: `finish_reason` (a truncated unit fails), names and numbers carried
  over, and the reproduction check against production's `prod_english` (RFC-0017 §1)
- [ ] MiLMMT on the packed sets, only if it stays a contender

## 2. The data inside the harness

- [ ] CometKiwi, MetricX and COMET into the harness's records: `score()` looks them up by item text and output, then
  `evh rescore` over every run ($0), so the leaderboard and paired tests read them directly
- [ ] The reading view: `evh sheet-show` / `comparison-items` for the operator's side-by-side reading
- [ ] Catalog screenshots of the baseline for the operator (asked 2026-12-10, not yet done)

## 3. The whole document (goal 2)

- [ ] Goal 2's podcast set: the nine whole episodes in the inboxes, production's own TranslateGemma translation as the
  baseline arm (D34)
- [ ] Document-context CometKiwi (`enable_context`) and the term-consistency ratio over them (D32), $0 for the baseline
- [ ] The candidates on the whole episodes (one DGX window, about 600 units)
- [ ] The judge (GEMBA-MQM plus the document categories), validated (D33): synthetic Frankensteins, then the ~30
  CometKiwi/MetricX disagreement items, then the operator's span reading of two whole episodes
- [ ] The judge on the disagreement set; the per-language gate (D29)

## 4. Decide and ship (first use case: the podcasts)

- [x] ~~The canary's engine~~ — TranslateGemma FP8 (D42b, operator 2026-12-11); the judge confirms in parallel
- [x] ~~**The full switch (D42b):** FP8 as `vllm-translate` on :8005~~ — 2026-12-11 20:03Z: chipi/infra 66cac2f,
  recreated as ops on the DGX (operator's go); 12.46 GiB loaded, 5/5 units end to end through the gateway; bf16 on
  standby (`docker-compose.bf16.yml`)
- [x] ~~RFC-0018 §7 prerequisites~~ — 2026-12-11: vllm-translate answers plain chat through
  chipi/translation-service's template (chipi/infra 8655186; 425/425 tokens offline, 20/20 tokens and outputs
  served); the mini gateway's `translate` alias (DGX, chat) falls back to `translate-cloud` (Qwen4-Max, Alibaba
  token plan), e27e429, both answer. The engine that answered is in `x-litellm-model-api-base` and
  `x-litellm-attempted-fallbacks` (the body's `model` is the alias). The fallback itself is not yet seen firing
  (the proxy refuses mock fallbacks); it shows the next time the DGX leaves prod mode
- [x] ~~The service, first slice~~ — chipi/translation-service 0.1 (e368137), live 2026-12-11 22:12Z at
  `https://translate.tail6d0ed4.ts.net` (MCP `/mcp`, OpenAPI, HTTP) on the mini behind Caddy (003f3bf); its key
  `translation-service` reaches translate and translate-cloud only. Segmentation, units with context across blocks,
  checks and retries, report; ~60 s per 1,000 words on the DGX
- [x] ~~Wire it into the harnesses~~ — 2026-12-11: Claude Code on the X3 and the MacBook (`claude mcp add --scope user
  translation`, both Connected), Open WebUI (MCP tool server on `assistant` and Chat) and LibreChat (MCP on the Homelab
  assistant agent; connected, tools translate and languages) via `apply-ui-config.py`, opencode (config resolves it;
  connection not seen)
- [ ] The service, next: glossary and editor repairs, term consistency, long-document jobs, transcripts, source
  detection; then goal 3 in the eval harness
- [ ] The first nightly run on FP8 (2026-12-12 00:00Z): its units checked (rules, CometKiwi against D42a's figures)
- [ ] Reprocessing earlier episodes with FP8: decided once international feeds are in (operator)
- [ ] MiLMMT stays the next candidate (the quality leader, D42a); LMT-60 waits for the service (D36)
- [ ] Swap in prod and let it run (D39), with the infra and podcast sessions

## 5. Orrery (alongside, out of English)

- [ ] Check Orrery's licence and provenance rules (ADR-047) for its text in the private bake-off repo
- [ ] Build one set per kind: `tr_orrery_essays_v1`, `tr_orrery_encyclopedia_v1`, `tr_orrery_missions_v1`,
  `tr_orrery_terms_v1` (§9)
- [ ] Check which of the 13 locales each engine supports
- [ ] Judge end to end against Orrery's Claude translations, blind, both orders, a judge from another family (D31);
  validate it on WMT's human MQM annotations

## 6. The service (second use case, RFC-0018; after the swap has run in prod, D39)

- [ ] The `/tokenize` check, then the `translate` model alias (hosted vLLM) and `translate-podcast` without fallback
- [ ] The service: segmentation, units with context, assembly; then the glossary and repairs via an editor alias
- [ ] MCP and OpenAPI faces; Claude Code and Open WebUI wired
- [ ] Evaluated as goal 3; the podcast pipeline moves to it last

## Deferred, not dropped

- TranslateGemma 27B and Qwen3-30B-A3B as arms (D37): only if D27 leaves the question open.
- The wider podcast draw (more feeds and topics, §10): for goal 2's per-language reading once the judge is validated.
