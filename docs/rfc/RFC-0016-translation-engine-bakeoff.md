# RFC-0016 — The translation engine bake-off

**Status:** Accepted (operator, 2026-12-10; drafted the same day). Stage 2 revised by [RFC-0017](RFC-0017-translation-bakeoff-stage2.md).
**Relates to:** [RFC-0013](RFC-0013-chat-model-bakeoff.md) and [RFC-0015](RFC-0015-vision-model-bakeoff.md) (the
chat and vision bake-offs; this RFC follows their method, for translation),
[`docs/wip/translation-service-plan.md`](../wip/translation-service-plan.md) (the 2026-11-04 proposal: translation as a
shared tool, English into Orrery's 13 languages; its bake-off is phase 2 here), podcast_scraper's ADR-157
(translation model and serving) and issue #2251 (V.3b, "quality benchmark across translation models on a quiet DGX",
open since 2026-10-02), [eval-harness](https://github.com/chipi/eval-harness) (the tool).

## Motivation

The podcast pipeline translates five languages into English. Summary, GI and KG run on the English
render. Since the multilingual arc, the engine is `google/translategemma-12b-it`, bf16, on vLLM on the DGX at `:8005`
(chipi/infra `infra/ai/vllm/translate/`), about 29 GiB in prod mode beside prod-vllm, llama-vision and the speech
services.

The choice was never tested against anything. ADR-157's 2026-10-02 amendment says so: the model was picked from
published WMT24++ numbers (MetricX 3.60 for 12B, 3.09 for 27B), licences and serving shape, and "no alternative has
ever been run". Issue #2251 is the open debt: re-measure throughput on an idle DGX (the recorded 4.3 tok/s was taken
on a ~96% loaded host), then compare candidates on real episodes.

What is known about today's engine (podcast_scraper docs, 2026-10 and 2026-11):

- **Quality:** an LLM judge (podcast-scraper-eval-data `translation_judge.py`, adequacy and fluency 1-5, error types)
  gave adequacy 3.4-4.8 across es, pt-BR, fr, de and it. Italian was 4.24-4.68 on scripted speech and 3.42-3.64 on a
  parliament recording. There is no pass mark.
- **Failure modes seen:**
  - silent truncation on long prompts;
  - translator commentary on 1 of 47 units;
  - chat replies to content-free units ("Mmm.");
  - terminology drift between units;
  - false "commentary" refusals that withheld whole episodes, fixed by a numbered single-sentence retry;
  - a show title translated.
- **Speed:** 85 units of a real episode took 525-574 s at concurrency 4, against 1,782-2,062 s serial.
  - Latency over 174 requests, serial: p50 5.6 s, p99 143 s.
  - Temperature 0 is not deterministic: 5 of 57 units differed between runs.

## What is decided already (operator, 2026-12-10)

- **Scope, phase 1:** the pipeline's question only. The five enabled source languages (es, it, pt, de, fr) into
  English, in the pipeline's own unit format. English into Orrery's 13 languages (the shared-tool proposal) is phase
  2, after this one decides.
- **Where:** this RFC; the work in its own private repo on eval-harness, as the chat and vision bake-offs.
  - podcast_scraper's #2251 points here.
  - The podcast session makes the final change (profile, prompt, ADR-157 amendment).
  - Infra serves the winner.

## Proposal

### 1. One project, outside this repo

`chipi/translation-bakeoff`, private, on the pinned eval-harness, the layout of `vision-bakeoff`:

- an adapter that sends one unit and returns the translation and its metrics;
- the scorers;
- the datasets frozen by hash;
- the runs committed.

Episode text is the shows' content: the repo stays private, and no transcript is published.

### 2. Datasets

| Set | What | Role |
|---|---|---|
| `tr_episodes_v1` | ~60 real units per language (300), a fresh draw by seed from non-English episodes the pipeline has transcribed, none from the 2026-10 reference shows, in the unit format the pipeline sends (numbered sentences, one turn) | deciding |
| `tr_hard_v1` | the failure modes as items: content-free units, units near the 2,048-token cap, names and numbers, titles, units the baseline refused or truncated in past runs | guard |
| `tr_flores_v1` | FLORES-200 devtest, 100 sentences per language into English, with human references | context: comparable with published numbers, and a check that the reference-free scores agree with reference-based ones |

- **Not WMT24++:** its 55 pairs run English into other languages, the wrong direction for phase 1. It returns in phase
  2.
- **To check at build:** FLORES-200's licence on the Hub (CC-BY-SA-4.0 expected), and its codes for the five
  languages.

### 3. Scoring

There is no human reference for the episodes, so the deciding set is scored three ways, each named in the result:

- **Rules (hard), every set:**
  - the output parses as the same number of numbered lines as the input;
  - the output is English (a language identifier);
  - no translator commentary and no chat reply;
  - no truncation (the finish reason, and an output-to-input length ratio inside bounds set from FLORES);
  - names and numbers in the source appear in the output.
- **A judge (soft), the deciding set:** the existing `translation_judge` rubric (adequacy, fluency, error types),
  reused, not rewritten.
  - The judges are validated before they decide anything, as in RFC-0014: a calibration judge (Claude), two plan
    judges, and agreement thresholds written first.
  - No human anchor: the operator reads none of the five languages (2026-12-10). The judges are anchored on FLORES
    instead: on its 500 sentences with human references, a judge's scores must rank arms as chrF and COMET do
    before it scores the episodes.
  - Judges get an explicit `max_tokens` (16k or more for reasoning models; eval-harness's default of 1,500 cuts them
    off).
- **Reference-free metrics, the deciding set:** MetricX-24 QE, if its licence allows (to check; CometKiwi is
  expected to be non-commercial and is then out).
- **Reference-based, FLORES only:** chrF and COMET (wmt22-comet-da).

### 4. What is measured besides quality

- **Throughput at concurrency 4** (the pipeline's setting), units per minute and tokens per second, on a quiet DGX.
  The baseline is measured first, which settles #2251's first item.
- **Memory:** the arm must fit prod mode beside prod-vllm, llama-vision and the speech services; the DGX's
  `MemAvailable` drop, steady and peak.
- **Cold load,** because translate is stopped and restarted on mode swaps (today up to ~400 s).
- **Licence,** checked from the model card at the pinned revision before the arm runs.

### 5. Arms

| Arm | Why |
|---|---|
| TranslateGemma 12B, bf16, as served | the baseline, 3 repeats |
| TranslateGemma 12B, FP8 | the open infra proposal (~12 GB instead of 29 GiB): no worse means memory back |
| TranslateGemma 27B | ADR-157's named upgrade path |
| MiLMMT-46-12B | ADR-157's eligible fallback |
| LMT-60-8B | ADR-157's eligible fallback; apache-2.0, which would end the Gemma-terms question |
| Qwen3-30B-A3B (prod-vllm, already loaded) | zero extra memory. ADR-157 rejected it as a general model translating its own input; here that is a hypothesis to measure, not a given |
| Hosted references: qwen4-max and deepseek-v4.1-flash on the Alibaba plan ($0), DeepL (paid, operator 2026-12-10) | a ceiling and a sanity check, as in RFC-0015. Content leaves the infra, so they are references, never candidates. DeepL is a dedicated MT engine: a ceiling from outside the LLM family |

- **Prompt:** each arm gets its own template, with the same unit format, because following the format is part of
  the job.
- **Not run:**
  - NLLB-200 (licence cc-by-nc);
  - Hunyuan-MT (its licence excludes the EU);
  - DeepL and Google Translate as candidates (data leaves the infra, unpinnable versions). DeepL runs as a
    reference only.

### 6. The decision rule (written before any candidate runs)

- **Gaps** are paired per-unit differences, candidate minus baseline, bootstrapped over units with a 95% interval.
  The margin is set in stage 2 from the baseline's own repeat spread, which is real here (temperature 0 varies).
- **To replace the baseline,** a candidate needs:
  1. **Better:** judge adequacy's interval above 0 on the five-language composite.
  2. **Not worse in any language:** non-inferior on each language within the margin.
  3. **Rules:** no more failures than the baseline on any rule, on `tr_episodes_v1` and `tr_hard_v1`.
  4. **Memory and speed:** it fits prod mode, and its throughput at concurrency 4 is at least the baseline's or keeps
     an episode within the pipeline's deadline (the number read from the profile at build).
- **A candidate that is non-inferior but not better** wins only if it frees memory (FP8, LMT-60, Qwen3-30B).
- **Among the arms that pass:** the best composite; on a tie, the least memory.

### 7. Stages

1. **Build:** the project, the datasets frozen, the scorers ported and tested, the licences checked.
2. **Calibrate:**
   - the baseline's throughput on a quiet DGX (#2251);
   - the judges' validation;
   - the baseline in 3 repeats;
   - the hosted references once;
   - the margin fixed.
3. **Candidates:** a 20-unit-per-language pilot, then full runs for the arms that pass the rules. 27B and the
   non-served models need DGX windows outside prod's nightly (23:45-03:00Z), agreed with infra.
4. **Decide:** the result goes to podcast_scraper (#2251, an ADR-157 amendment); infra deploys.
5. **Monitor:** the pipeline's own judge on a sample of nightly units, against the bake-off's numbers.

## Open questions (answered by the operator, 2026-12-10)

1. **DeepL as a paid reference:** yes. About $25 per million characters, a few dollars for the ~300 units; the
   episode text leaves the infra for it.
2. **Who reads what:** none of the five languages. The judges are anchored on FLORES (§3).
3. **Episodes:** a fresh draw, with no overlap with the 2026-10 reference shows or any prompt tuning.
4. **Phase 2:** distant future. The goal of this RFC is the five languages, and the podcast pipeline running the
   best choice in prod.

## Alternatives considered

- **No bake-off:** keep the best bet. #2251 stays open, and the 29 GiB and the failure modes stay unexamined.
- **WMT24++ / FLORES only:** cheap and comparable, but not the pipeline's text, format or failure modes. Kept as
  context.
- **Inside podcast-scraper-eval-data:** its judge is there, but the chat and vision bake-offs set the pattern of one
  project per bake-off on eval-harness. The judge is reused from there.

## Discussion

- 2026-12-10 — Drafted from the operator's ask ("plan another bake-off after vision and chat: translation engines,
  and assess if the one we have is the best pick").
  - Scope: the pipeline's five languages first; a homelab RFC and its own repo (operator).
  - Facts gathered from podcast_scraper (ADR-157, MULTILINGUAL_ARC, the non-English reference-show notes), chipi/infra
    and this repo's translation-service plan.
- 2026-12-10 — The operator's answers to the open questions (recorded above):
  - DeepL is a paid reference.
  - The operator reads none of the five languages, so the judges are anchored on FLORES.
  - The episodes are a fresh draw.
  - en→X is distant future.
  - The aim, in the operator's words: the five languages, and the podcast pipeline running the best choice in prod.
- 2026-12-10 — Accepted by the operator ("Accept and start stage 1"); the operator is creating the DeepL API key.
