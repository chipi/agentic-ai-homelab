# RFC-0017 — The translation bake-off, stage 2

**Status:** Accepted (operator, 2026-12-10: "Go" on the revised path; drafted the same day).
**Revises:** [RFC-0016](RFC-0016-translation-engine-bakeoff.md) §2 (datasets), §3 (scoring), §6 (the margin) and §7
(stages 2 and 3). Everything RFC-0016 decided and this RFC does not change still holds.
**Work:** [chipi/translation-bakeoff](https://github.com/chipi/translation-bakeoff) (private; publisher transcript
text lives only there).

## Motivation

Stage 1 ran on 2026-12-10: the baseline on a quiet DGX, three hosted references, two reference sets and one episode
set. It answered #2251's throughput question and showed what the stage 1 design could not decide:

- The episode set is one show per language, with too few units in French (19) and Italian (31) to judge "not worse in
  any language".
- The metrics disagree on the ranking: the reference-based ones put the baseline last, the reference-free one
  first, and that metric is one the baseline was trained against.
- The reference sets are scored one sentence at a time, a format production never sends.

An independent review (the advisor, Claude Fable 5.1, 2026-12-10) named these and a cheaper order of work. The
operator accepted the revised path. This RFC records every stage 1 decision and result, and the design for stage 2.

## Stage 1: decisions (all 2026-12-10)

| # | Decision | By | Why |
|---|---|---|---|
| D1 | Store ~300 units of publisher transcript text in the private repo only, each show's URL and retrieval date recorded | operator | the deciding set has to be production's own units |
| D2 | Use ingestion's item 10 output (five shows, one episode each) as the episode source, not a prod export | operator | prod had no non-English episodes |
| D3 | sacrebleu, unbabel-comet, MetricX and lingua-language-detector allowed in the project's venv | operator | the scorers |
| D4 | DeepL API Free as a paid-tier reference, called directly, not through the gateway | operator | a dedicated MT engine as a ceiling outside the LLM family |
| D5 | A `translation-bakeoff` gateway key, $1 guard, the `transbake-*` aliases only (all $0) | operator | the chat arms and references |
| D6 | The baseline's DGX run goes before llama-vision's v2 run and ingestion's top-up | operator | baseline first, in prod mode, without a mode swap |
| D7 | The baseline runs as production does: the pipeline's prompt byte for byte (pinned by its own test), the gateway's translate pass-through, one request at a time for quality, concurrency 4 for throughput | agent, per RFC-0016 | a baseline unlike production measures nothing |
| D8 | The baseline's episodes once, not three times | operator | its three FLORES repeats were byte-identical: on its own server at temperature 0 it is deterministic |
| D9 | The goal points at episodes v2 (all five languages) once the Italian episode arrived; the references re-run on v2 | agent | a superset by construction (the draw is seeded per language) |
| D10 | Hosted references keep the plan's default reasoning, as RFC-0015's references did | agent | consistency between bake-offs; recorded on each system |
| D11 | DeepL runs once per set | agent | deterministic in its smoke, and three runs would use half the monthly free quota |
| D12 | Non-commercial data is acceptable for private scoring | operator | it only scores engines: nothing trains on it, nothing ships. Reverses RFC-0016's exclusion of CometKiwi |
| D13 | Europarl-ST added as a spoken guard set | operator | speech with human references; the episodes have none |
| D14 | MetricX-24 gets its own venv (`.venv-metricx`, pins in `requirements-metricx.txt`) | agent | its code needs transformers 4.46 and NumPy 2, COMET's stack NumPy 1.x; neither is downgraded under the other |
| D15 | The 30-episode wider draw (15 shows, 16.2 h of audio, ~8-9 h of DGX) is held | operator | stage 2's order: candidates first, a smaller draw only if one comes close |

## Stage 1: results

- **Throughput** (quiet DGX, concurrency 4, the 222 episode units): 18.1 units a minute, 34.6 generated tokens/s,
  0 errors; latency per unit median 7.9 s, p90 29.5 s, max 86.8 s. One request at a time: 4.1 s a FLORES sentence,
  15.1 s an episode unit. `docs/baseline/throughput_episodes_c4.json` in the project.
- **Memory:** `docs/baseline/dgx_memory.csv`: MemAvailable ~9.5-10.0 GB through the run; vllm-translate's
  resident memory 1.7 GB (the weights are in GPU memory).
- **Quality:**

| Arm | FLORES chrF | FLORES COMET | FLORES MetricX-QE | Episodes MetricX-QE | Episode rules | Europarl chrF / COMET |
|---|---|---|---|---|---|---|
| TranslateGemma 12B (baseline) | 63.6 | .886 | 1.82 | 4.12 | 100% | not yet |
| DeepL | 66.1 | .893 | 1.86 | 4.08 | 100% | 57.6 / .826 |
| deepseek-v4.1-flash | 67.3 | .893 | 1.99 | running | 94% (12 line-count mismatches) | not yet |
| qwen4-max | 67.6-67.8 | .894-.895 | 1.98 | 4.43-4.50 | 100% | not yet |

MetricX is lower-is-better. chrF and COMET are means of per-sentence scores, not corpus-level, so they are not
comparable with published tables.

- **Read with care:** the baseline trails the references in every language on chrF and COMET (smallest in Spanish,
  largest in Portuguese and German). It leads on MetricX-QE, a metric its training used as a reward (below). On the
  episodes no metric separates it from DeepL.
- **Corrections made during stage 1:**
  - an extra newline in the baseline's prompt, caught by the byte-identity test before any run;
  - runs recorded `dirty` because a commit picked up half-written run files: run output is committed after runs end,
    never during them;
  - the English check flagged two-word units and an English unit dense with Portuguese names: it skips units under 4
    words, and every 0 is read by hand.

## Stage 2: the revised design

### 1. Metrics

- **MetricX-24 QE is descriptive only.** TranslateGemma's technical report (arXiv 2601.09012) uses MetricX-QE as a
  reinforcement-learning reward, so it cannot referee a comparison that includes TranslateGemma.
- **CometKiwi (wmt22-cometkiwi-da) is the reference-free metric instead**, now allowed by D12. It is not TranslateGemma's
  reward model; if a later report says otherwise, it is demoted the same way.
- **Per line, not per unit.** Scores are computed for each aligned line, averaged per unit, then per language.
  Joining a unit's lines hides swaps and merges, and lets a 28-sentence unit count as one.
- **Rules finished as RFC-0016 §3 listed them:** a `finish_reason` of `length` counts as truncation; names and
  numbers in the source must survive into the English.
- **Reproduction check:** the baseline's outputs on the episode units are compared with production's own English for
  the same units (in the ledger). Identical, or the adapter is wrong.

### 2. Datasets

| Set | Role | Change |
|---|---|---|
| `tr_flores_packed_v1` | context, references | FLORES sentences packed into numbered units of 2-6 consecutive sentences of one document (the devtest has 281 documents of 1-6 sentences), so the reference metrics see production's format |
| `tr_europarl_packed_v1` | guard, references | consecutive Europarl-ST segments of one speech, packed the same way. Its source is the edited proceedings, not ASR: a domain guard, not a disfluency guard |
| `tr_episodes_v2` | deciding (for now) | as stage 1, plus production's failed units if any (none failed in item 10) |
| `tr_hard_v1` | guard | built from units production failed on, and from the hard cases RFC-0016 §2 listed |
| `tr_flores_v1`, `tr_europarl_v1` | kept | the single-sentence sets stay for comparison with stage 1 |

### 3. Order of work

1. **Run the candidates now,** a 20-unit-per-language pilot, then full runs on the packed sets and episodes v2:
   - Qwen3-30B-A3B (prod-vllm, already served): in a quiet slot after ingestion's top-up.
   - MiLMMT-46-12B and LMT-60-8B: not served today; a DGX window agreed with infra, outside prod's nightly. Prod mode
     has no room for them beside the translate and vision services.
   - TranslateGemma FP8 and 27B: as RFC-0016 §5.
2. **Read the candidates against the baseline** on paired COMET, CometKiwi and the rules.
3. **If no candidate comes within the margin:** keep TranslateGemma, and test FP8 for the memory it would free. No
   draw, no judge.
4. **If one comes close:** a smaller draw (one episode per show, or each show's first 15-20 minutes: about 3 h of DGX
   for the same number of units, at least 60 per language), then the validated judge decides.

### 4. The judge, if step 4 is reached

- **Not from an arm's family.** qwen4-max and deepseek are arms, so the judge is a Claude model.
- **MQM-style error spans,** pairwise, source-based, with the two outputs' positions swapped and both orders kept.
  English error spans are something the operator can read.
- **Validated before use:** on packed FLORES and Europarl, where the COMET gap between two outputs is large, the
  judge must agree with COMET's winner at a rate fixed before it runs.
- **Its model and cost** are the operator's call when step 4 is reached.

### 5. The margin

RFC-0016 §6 set the margin from the baseline's repeat spread. The baseline has none: it is deterministic (D8). The
margin is instead the hosted references' run-to-run spread on the same metric (qwen4-max: 0.2 chrF, 0.002 COMET over
three FLORES runs), or a minimum effect fixed before the candidates run, whichever is larger.

## Stage 2: decisions (2026-12-10 and 11)

| # | Decision | Why | Who |
|---|---|---|---|
| D16 | `tr_episodes_v3` replaces v2 as the deciding set: v2 plus ingestion's top-up (Il Mondo it, L'Heure du Monde fr, 2026-12-09/10, translation stage included), 60 per language by the same seed; de/es/pt items unchanged, it 31 to 60, fr 19 to 60 (292 units) | v2's Italian and French were too thin to read per language | operator ("run all four", "add translation", in ingestion's chat); agent built the set |
| D17 | The candidate window ran on 2026-12-10, 19:04-22:13Z (moved from 12-11 09:00Z), llama-vision paused, vllm-translate and prod-vllm untouched | the operator's choice, in infra's chat | operator; infra ran the DGX side |
| D18 | Both candidates served with online FP8 weights, not their published bf16, with a pinned 2 GiB KV cache, on 127.0.0.1:8007 behind an API key, reached by an ssh tunnel | bf16 does not fit beside prod with only llama-vision paused (about 20 GiB free); 8007 is outside the tailnet grant | infra's review of chipi/translation-bakeoff `infra/` (ee5e255) |
| D19 | Each candidate uses its model card's prompt, greedy at temperature 0 | the fairest reading of a translation model is its own documented use | agent |
| D20 | LMT-60 runs one sentence per request, the numbered lines rebuilt by the adapter (`tr_lmt60_8b_dgx_sent`) | with whole units it returned one paragraph on 5/5 smoke units, with or without the pipeline's line instruction; a sentence-level model needs this to fit the pipeline. Cost: each sentence is translated without its neighbours | agent; the hard set's `context` case tests the cost |
| D21 | The margin for CometKiwi is 0.0013: the largest system-score spread between any two of qwen4-max's four episode runs (three v2 repeats and v3, on shared items) | §5: the references' run-to-run spread on the same metric. No minimum effect was fixed before the candidates ran, so the spread is the margin | agent, by §5's rule |
| D22 | Paired non-inferiority: per item candidate minus baseline, bootstrap over items (10,000, seed 20261211), one-sided 95% lower bound above minus the margin; overall and per language (`scripts/paired_test.py`) | §3 step 2 | agent |
| D23 | `tr_hard_v1` (133 units) from the same ledgers: long (200+ words), short (3 words or fewer), numbers, names (not German), and `context` (4+ sentences, one of 5 words or fewer), up to 8 per case per language. Production failed no unit (608 "ok"), so no failed-unit case | RFC-0016 §2's failure modes, plus the case D20 puts at risk | agent; the operator asked for it 2026-12-11 |
| D24 | A second window, 2026-12-11 from 07:51Z, for the candidates on `tr_hard_v1` | the operator's go, in infra's chat | operator |
| D25 | DeepL is out for `tr_episodes_v3`: its monthly quota ran out (1,000,000 characters) at 273 of 292 units | raising the limit costs money: the operator's call, not taken | open |
| D26 | Stopped runs are kept in `data/stopped_runs/`, outside the harness's run tree, with a README | RFC-0013's rule (kept, not deleted); `evh run --resume` with `--items` writes a new run rather than finishing the old one | agent |

## Stage 2: results so far

`tr_episodes_v3`, 292 units (rules on every arm; CometKiwi per line, reference-free):

| Arm | rules_pass | CometKiwi | de | es | fr | it | pt | Throughput, 4 in flight |
|---|---|---|---|---|---|---|---|---|
| TranslateGemma 12B (baseline) | 1.000 | 0.825 | .803 | .831 | .820 | .843 | .828 | 18.1 units/min (stage 1) |
| LMT-60-8B FP8, per sentence | 1.000 | 0.828 | .806 | .832 | .824 | .847 | .832 | 53.4 units/min |
| MiLMMT-46-12B FP8 | 0.993 | 0.828 | .809 | .834 | .826 | .841 | .832 | 14.4 units/min* |
| qwen4-max (reference) | 1.000 | 0.830 | .809 | .837 | .825 | .847 | .833 | - |
| deepseek-v4.1-flash (reference) | 0.949 | 0.814** | .809 | .791 | .807 | .829 | .832 | - |
| DeepL (273 units, quota) | - | 0.829 | .811 | .837 | .822 | .852 | .825 | - |

\* MiLMMT's 2 GiB KV cache (6,870 tokens) holds about 3 requests, so 4 in flight queued; TranslateGemma's v3 run shared
the DGX at the time. \*\* Over the lines whose count matched.

MiLMMT's two rule failures: a unit with a 2,271-character first line, all ten lines merged into one; and "1. episodio
…" rendered as "Episode 1: …", breaking the numbering.

Paired non-inferiority against the baseline (D21, D22; margin 0.0013):

| Candidate | Mean gain | Lower 95% | Overall | Per language, shown not worse |
|---|---|---|---|---|
| LMT-60 | +0.0034 | +0.0012 | not worse (and above zero) | it, pt; de, es, fr not shown (lower bounds -0.002 to -0.004) |
| MiLMMT | +0.0038 | +0.0002 | not worse | de, fr; es, pt not shown; it mean -0.0014, lower -0.014 |
| qwen4-max | +0.0053 | +0.0032 | not worse | all five |

"Not shown" per language means about 60 units cannot bound the gap within a margin of 0.0013, not that the candidate is
worse. RFC-0016's "no worse in any language" is therefore not yet met for either candidate.

LMT-60 on the reference sets: packed FLORES chrF 66.9, COMET .892; packed Europarl chrF 58.6, COMET .826 (DeepL 67.9 and
58.8 chrF).

**Reading so far:** LMT-60 is at least as good as the baseline overall on CometKiwi, runs about 3 times faster and
needs about 9 GiB of weights at FP8 against the baseline's 23 GiB at bf16. Its per-sentence mode is the open risk. Not
yet in: MetricX QE on v3 (descriptive), the candidates and references on `tr_hard_v1`, and any human reading.

## Not covered

- Whether production's own concurrency changes the baseline's output (batching can break determinism): the
  reproduction check covers the episodes at concurrency 1 only.
- deepseek-v4.1-flash's line-count failures are not yet read unit by unit.
- DeepL on the 19 Portuguese units of `tr_episodes_v3` (quota, D25).
- The wider draw's show list (ingestion, 2026-12-10) is kept, not approved.
- Per-language non-inferiority for both candidates: about 60 units per language cannot meet a 0.0013 margin.
- Whether LMT-60's per-sentence mode loses meaning across sentences: `tr_hard_v1`'s `context` case has 23 units, and
  only 1-3 in es, it and pt.
- The candidates were served at FP8, not as published; a bf16 reading was not possible beside prod.
- No person has read the outputs side by side; every number here is a metric.

## Alternatives considered

- **The 30-episode draw first:** 8-9 h of DGX before knowing whether any candidate is close. Rejected for now (D15).
- **Keeping MetricX-QE as a deciding metric:** rejected; its use as TranslateGemma's reward makes it a biased referee
  here.
- **A judge anchored only on the four arms' FLORES ranking:** too weak, since the arms are within 1 chrF.

## Discussion

- 2026-12-10 — Stage 1 ran; the advisor reviewed the design (its claims checked: the MetricX reward is in the
  TranslateGemma report; the failed-unit exclusion is real in the code but empty in item 10's data).
- 2026-12-10 — The operator: "Go" on the revised order; each bake-off gets RFCs that record every decision.
- 2026-12-10 — The candidate window ran (D17-D20): MiLMMT 19:04-20:46Z, LMT-60 20:51-22:13Z, both cleanly closed by
  infra. The operator's "stop" at 20:53Z paused it for about 7 minutes.
- 2026-12-11 — The paired test (D21, D22) and `tr_hard_v1` (D23); a second window for the hard set (D24). The operator:
  same quality for less memory is already a win, and 3 times faster as well; next, practical challenges from our own
  work, read as whole translations.
