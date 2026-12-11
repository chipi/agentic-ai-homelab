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
58.8 chrF). **Not paired with the baseline:** TranslateGemma has run single-sentence FLORES (500 sentences), not the
packed sets, so these numbers sit beside different items (corrected after the advisor's review, 2026-12-11).

Two figures above need their caveat (advisor's review): LMT-60's rules_pass of 1.000 holds by construction, because
the adapter rebuilds its numbered lines (D20), so the line-count rule cannot fail for it; and "3 times faster" is an
estimate, measured in different windows and counting units, not requests, for a per-sentence arm.

**Reading so far:** LMT-60 is at least as good as the baseline overall on CometKiwi, faster and smaller (about 9 GiB of
weights at FP8 against 23 GiB at bf16), and behind on MetricX; the quality question is open (below).

MetricX-24 QE on `tr_episodes_v3` (descriptive only, lower is better; it was TranslateGemma's RL reward, so it
favours the baseline by construction): TranslateGemma 4.12, DeepL 4.13 (273 units), MiLMMT 4.24, qwen4-max 4.41,
LMT-60 4.77, deepseek 5.14. LMT-60 is behind qwen4-max and DeepL as well.

**Why, checked (advisor's review, recomputed by `scripts/gap_by_length.py`):** LMT-60 minus TranslateGemma by
sentences per unit:

| Sentences per unit | Units | CometKiwi difference | MetricX difference (lower is better) |
|---|---|---|---|
| 1 | 82 | +0.0063 | +0.594 |
| 2-3 | 98 | +0.0000 | +0.586 |
| 4-6 | 50 | +0.0032 | +0.984 |
| 7+ | 62 | +0.0050 | +0.555 |

On one-sentence units, where the per-sentence mode changes nothing, the MetricX gap is the same as overall. **So it is
not lost context** (the hypothesis this RFC first wrote here was wrong). The reward bias accounts for about 0.2 (on
one-sentence units MetricX puts qwen4-max 0.20 behind TranslateGemma while CometKiwi puts it ahead); the rest is
style: LMT-60 is terser and more literal (median 0.92 of TranslateGemma's length on one-sentence units), with one real
meaning change among the six largest gaps read, while TranslateGemma paraphrases and once added a wrong gloss, which
MetricX rewarded and CometKiwi penalised. **Neither reference-free metric decides between the two;** reference-based
metrics on the same items and the judge do (§14).

## Stage 3: from units to documents (proposed 2026-12-11, for the advisor's review)

The operator, 2026-12-11: no shadow mode (prod cannot run two translators, and the operator does not want to); the
engine is to be a translation service for the operator's other projects, not only the podcasts (Orrery, the chat in
Open WebUI); more feeds and topics; and the question below.

### 6. The problem: good paragraphs, a Frankenstein document

Every measure so far scores a piece of a document: CometKiwi one line, MetricX and the rules one unit (a speaker turn
of a few sentences), chrF and COMET a sentence or a packed run of 2-6. Production translates a document the same way:
the pipeline splits an episode into turn-bounded units and sends each alone (`translation_context_sentences` 0), and
LMT-60 goes further, one sentence at a time. A document can then fail in ways no unit score sees:

- **consistency:** a person, place, organisation or technical term rendered differently from one unit to the next
  ("delta-v" as a term in one paragraph, a paraphrase in the next; a show's name translated once and kept once);
- **reference across units:** a pronoun, an ellipsis or "the latter" whose antecedent sits in the previous unit,
  resolved wrongly or into the wrong gender;
- **register and voice:** formal and informal address, tense or narrator voice switching between units;
- **boundaries:** words dropped or doubled where units meet; a sentence split across two turns translated as two
  fragments;
- **structure:** in written documents, headings, lists, links, numbers with units and Markdown lost or reordered;
- **flow:** connectives ("however", "so") that no longer connect, repeated openings, a summary that reads as a list.

100 well-scored units can still read as stitched. Nothing in stages 1-2 measures it. (The MetricX gap above is not a
sign of it: it is the same on one-sentence units.)

### 7. How a document is translated (the technique)

| Option | How | For | Against |
|---|---|---|---|
| A. Units, no context | today: split at turns (speech) or paragraphs (text), each unit alone | simple; parallel; a failed unit fails alone | every problem in §6 |
| B. Units with context | each unit carries the previous N source sentences (and optionally the previous unit's translation) as context lines, not to be translated; the pipeline already has the knob and the rules already parse context lines | small change; keeps parallelism if only source context is used | context costs tokens (the candidates serve 4,096); sentence-level models (LMT-60) may translate the context too |
| C. Whole document in one call | the whole text to one long-context model | the model sees everything | 4,096-token serving limit on the DGX models; MT models are trained on sentences and short paragraphs; one failure loses the document; no parallelism |
| D. Glossary first, then units, then a check | pass 1 extracts names and terms with one translation each (from a glossary when the project has one, as Orrery does); pass 2 translates units with the glossary entries that occur in them, plus source context (B); pass 3, assembly, checks consistency and structure and re-sends only the units that break them | fixes consistency, the commonest failure, at its cause; keeps units, parallelism and the 4,096 limit; works with any engine behind the alias | three steps to build and test; the glossary pass needs a capable model |

**Recommended: D,** built in steps: B first (the cheapest, already supported), then the glossary, then the check.
The engine stays a unit translator behind the gateway's `translate` alias; the document logic lives in one service,
so every engine is compared inside the same pipeline.

### 8. How a document is evaluated

| Option | Measures | Cost | Limits |
|---|---|---|---|
| 1. Consistency and structure checks, automatic | per document: the share of repeated source names and terms rendered the same way each time; numbers and units carried over; Markdown elements (headings, lists, links) kept; length ratio | $0, every run | finds inconsistency, not wrongness; needs term extraction (the glossary, or capitalised spans) |
| 2. Context-window metrics | CometKiwi and MetricX over sliding windows of 2-3 consecutive units instead of single lines | $0 (X3 CPU) | still local; windows are not the whole story |
| 3. A whole-document judge | a Claude model (not an arm's family, as §4) reads source and assembled translation and marks document-level errors: inconsistency, wrong reference, register break, omission, structure loss, with spans; pairwise with positions swapped | paid per document | must be validated (agreement with option 5 on a small set) before it decides anything |
| 4. Round trip (out of English) | translate to the target and back, compare with the original | $0 | weak: two errors can cancel, a paraphrase scores as an error |
| 5. The operator reading | blind pairwise reading of whole documents (A/B hidden), a verdict and the reason | the operator's time | few documents; the ground truth the others are checked against |

**Recommended: 1 and 2 on every run as gates, 3 as the decider once validated against 5 on about 6 documents.**
(Refined by §14: D32 the established forms, D33 the validation, round trip dropped.)
Option 4 only as a smoke test for languages with no reader.

### 9. The reality test: Orrery

Orrery holds English source written for readers, in the languages the bake-off covers and more (14 locales: en-US,
es, fr, de, pt-BR, it, nl, sr-Cyrl, zh-CN, ja, ko, hi, ar, ru). Counted in `static/data/i18n/en-US.*.json`
(2026-12-11):

| Kind | Entries | English words | What it tests |
|---|---|---|---|
| essays | 13 | 38,598 (about 3,000 each) | long-form argument and voice: the best whole-document test |
| science encyclopedia | 186 pages | 84,500 (about 450 each) | dense technical terms, numbers and units, cross-references |
| programs | 42 | 51,710 | history and names |
| missions | 126 | 31,302 | names, dates, figures |
| fleet | 290 | 31,972 | short descriptive entries |
| core and glossary | 487 | 45,339 | UI strings and a term list |

Orrery's own translations were made by an LLM first pass (Orrery ADR-033), so they are silver at most: usable to
see where engines disagree, not as answers. The glossary gives the term list for option 8.1 and the glossary pass (D).

**Proposed sets, one per kind of text** (each kind fails differently, so they are never mixed in one set), English
into es, fr, de, it and pt-BR (the bake-off's languages, the opposite direction to the podcasts), whole documents with
their Markdown:

| Set | From | What it is for |
|---|---|---|
| `tr_orrery_essays_v1` | 4-6 of the 13 essays, whole | long-form voice and argument across about 3,000 words: the document measures (§8) |
| `tr_orrery_encyclopedia_v1` | 12-20 science pages across its topics (cosmology, exoplanets, history, life in space, ...) | terminology, numbers and units, cross-references between pages |
| `tr_orrery_missions_v1` | 6-10 mission and program pages | names, dates, figures |
| `tr_orrery_terms_v1` | the glossary terms in the sentences that use them | term consistency (§8.1), and the glossary pass (D) |

Later, the other eight locales for the engines that support them (not yet checked per engine).

Not covered: whether Orrery's licence and provenance rules (ADR-047) allow its text in a private bake-off repo (it is
the operator's own text, so likely, but not checked).

### 10. More podcast material

The wider draw (ingestion's show list, 2026-12-10) widens the podcast side: more feeds and topics (news, science,
culture, sport, interviews), whole episodes kept together so §8 can score them as documents. It is the podcast half
of the document-level test; one episode per show is enough for the document measures.

### 11. The end-to-end use: a translation service

Moved to its own RFC: [RFC-0018](RFC-0018-translation-service.md), the translation service (operator, 2026-12-11:
a separate problem, the same whichever engine wins). The bake-off evaluates the service as goal 3 (§13).

### 12. How the winner is chosen without shadow mode

Shadow mode is out. (Revised by §14: the margin D28-D29, Orrery D31, deciding and shipping D35.) The choice is made on
three use cases, each with its own sets, at the document level:

| Use case | Direction | Sets | Decides |
|---|---|---|---|
| Podcasts | into English | episodes v3 (units), hard v1, whole episodes from the wider draw | yes |
| Orrery | out of English | `tr_orrery_essays_v1`, `tr_orrery_encyclopedia_v1`, `tr_orrery_missions_v1`, `tr_orrery_terms_v1` | yes |
| Chat | both | a handful of the operator's own texts | read, not scored |

A candidate replaces the baseline when, through the same service (D, [RFC-0018](RFC-0018-translation-service.md)): it passes 8.1 and 8.2 on every set, it is not
worse on the validated judge (8.3) in any use case, and it is not worse on the unit metrics; then memory and speed
decide between candidates that pass. The weights between use cases are the operator's call.

**Recommended next steps, in order:** (1) the advisor reviews §6-§12; (2) option B in the adapter and a rerun of
the candidates with source context (one DGX window); (3) the automatic document checks (8.1, 8.2) over the existing
runs; (4) the Orrery sets, essays and encyclopedia first; (5) six documents read by the operator to validate the
judge; (6) the service, [RFC-0018](RFC-0018-translation-service.md).

### 13. In the harness's terms: goals, datasets, arms, judges

The work so far already follows the harness's ladder; stage 3 continues it instead of starting a new structure.

1. **Arms:** an engine with its prompt and serving (TranslateGemma, LMT-60 per sentence, MiLMMT, the references).
   Later, the same engine with option B or D is a new arm, so the document technique is compared like an engine.
2. **Judges calibrated first:** a document judge (§8.3) is a harness scorer (`scorer-new`), validated against the
   operator's ratings (`judge-validate`) before any goal uses it. Its ratings set is the six documents of step 5.
3. **Goal 1, `podcast_translation`** (exists): what a good translation is at the unit level, sentences and
   paragraphs: the rules, CometKiwi, chrF and COMET.
4. **Goal 2, `translation_document`** (new): the same arms, judged at the document level: the consistency and
   structure checks (8.1), the window metrics (8.2) and the validated judge (8.3) as its axes.
5. **Goal 3, `translation_service`** (later): the service end to end ([RFC-0018](RFC-0018-translation-service.md)): document in, document out, plus latency
   and failure behaviour.

**Datasets are shared, not owned by a goal.** Each set is built once with fields that say what it is (`kind`:
episode, essay, encyclopedia, missions, terms; `direction`; `lang`; and a hardness tier where it applies, so
`tr_hard_v1`'s cases become a field other sets can carry too). A goal names the sets it uses and gives each a role
(deciding, guard, context) and its own metrics: `tr_episodes_v3` is deciding for goal 1; goal 2's podcast set is the
nine whole episodes in the inboxes (v3 is a sample and cannot be reassembled, §14); an essay set is a guard in goal 1
(unit metrics) and deciding in goal 2.

**The service is different code.** The bake-off repo evaluates; the translation service ([RFC-0018](RFC-0018-translation-service.md)) is its own project,
and the harness evaluates it as one more arm.

### 14. The advisor's review and the revised plan (2026-12-11)

The advisor (Fable 5.1) reviewed stage 2 and §6-§13 with RFC-0018; the operator accepted the review ("OK on advisor
feedback") and added the decisions below. The corrections are made in place above (the MetricX reading, the unpaired
FLORES figures, the rules_pass and speed caveats, the whole-episode set).

| # | Decision | Why | Who |
|---|---|---|---|
| D27 | **TranslateGemma 12B at FP8 joins as an arm now** (`tr_tg12b_fp8_dgx`: the baseline's model, revision and prompt byte for byte, only the precision changed; `infra/candidate-tg-fp8.yml`), on `tr_episodes_v3` and `tr_hard_v1` | the cheapest test of the operator's goal, the same quality for less memory, without a new engine, prompt or pipeline change. It was in RFC-0016 §5 and §3 step 3 above and never run | operator ("immediately"); window by infra with the operator's go |
| D28 | **Noise and margin are separate.** The noise floor is the reference's run-to-run spread, 0.0013 CometKiwi (D21 measured it). The margin is a meaningful effect, fixed now, before any further run: **proposed 0.0027 CometKiwi, half the gap between the baseline and the best reference (qwen4-max, +0.0053)**, the operator to confirm the number | D21 took the noise as the margin, which made "not worse in any language" unprovable at about 60 units per language by design, not by data | operator: separate noise and define a margin; the value proposed |
| D29 | Per language, the gate is: the lower bound above minus the margin where the units allow it, and otherwise **no language in which the validated judge prefers the baseline** | 0.0027 per language still needs about 4 times today's units; the judge reads what the metrics cannot | advisor; operator accepted |
| D30 | **When the two reference-free metrics disagree in sign at system level, both are descriptive** and the disagreement set goes to the judge | CometKiwi and MetricX disagree on LMT-60 (above) | advisor; operator accepted |
| D31 | **Orrery's translations were made with Claude** (operator): a second perspective, "no hard judgment", not references. Orrery is a **practical end-to-end use case:** the service translates whole Orrery documents and they are judged at the document level against Orrery's current Claude translation, pairwise and blind, both orders, to learn whether what runs here would translate some of them better | the operator reads none of Orrery's target languages, so the out-of-English judge needs an anchor other than the operator's reading. A Claude judge may prefer Claude's own translations, so this comparison uses a judge from another family, or reports the bias; WMT's human MQM annotations (en-de, en-es; to be verified) validate the judge for out-of-English | operator; the anchor and bias from the advisor |
| D32 | **The document measures use the established forms:** document-context COMET and CometKiwi (`enable_context` in the installed COMET library, units fed in document order) for §8.2; a term-consistency ratio for §8.1; the judge in GEMBA-MQM's taxonomy and weights (accuracy, fluency, terminology, style; minor 1, major 5, critical 25 per 100 words) plus the document categories (inconsistency, wrong reference, register break, boundary loss); **round trip (§8.4) dropped** | a rubric of our own would not be comparable; the library already has document context, at $0 | advisor; operator accepted |
| D33 | **The judge is validated in three steps before it decides:** (1) synthetic Frankensteins with known answers (a term's rendering swapped across units, register flipped in two units, a boundary sentence dropped), which it must prefer the original to every time; (2) the about 30 items where CometKiwi and MetricX disagree most; (3) the operator's reading of two whole episodes in English, marking problem spans (not one verdict per document), with a third English (qwen4-max or DeepL) as a meaning pivot and two passages repeated with the arms swapped to measure the operator's own agreement | six verdicts validate nothing; spans give tens of data points per document | advisor; operator accepted |
| D34 | **Goal 2's podcast set is the nine whole episodes** in the inboxes (item10, item10c), with production's own TranslateGemma translation as the baseline arm at $0 | `tr_episodes_v3` is a seeded sample and cannot be reassembled into episodes | advisor |
| D35 | **Ship without shadow mode by a canary:** the chosen engine takes a few nightly episodes behind its own alias, with RFC-0016 §7 step 5's monitor sample, rolled back by switching the alias. The engine is first decided for its first use case, the podcasts, on goal 1, the hard set, the judge on the disagreement set and D27, not after the service (RFC-0018) exists; goals 2 and 3 confirm or revise | the operator rejects shadow mode; waiting for the service would replace it with a longer wait | advisor; operator accepted |
| D36 | **LMT-60 cannot enter today's pipeline** without per-sentence splitting (D20): putting it in prod means the service (RFC-0018) first, or a change in the pipeline's adapter. Option B (source context, §7) is not available to it, since it merges lines | recorded so the choice is not made without it | advisor |
| D37 | Arms named and never run: TranslateGemma 27B and Qwen3-30B-A3B (prod-vllm, the `transbake-qwen3-30b-dgx` alias) **are deferred**, not dropped; D27 runs first, and they run only if it leaves the question open | they were in RFC-0016 §5 and §3 above without a record of why they did not run | agent, recorded |
| D38 | **The engine is the operator's universal translation engine, not a podcast engine.** The podcasts are its first use case; Orrery and the chat follow, through the service (RFC-0018). The harness goal `podcast_translation` is that first use case's goal, and each later use case gets its own goal over the shared datasets (§13) | the operator, 2026-12-11 | operator |
| D39 | **The order: decide, swap in prod, let it run, then the service.** The chosen engine replaces TranslateGemma in prod (canary first, D35) and runs there; only after that is the service (RFC-0018) built, exposing the engine to other agents in their harnesses: **the engine's second use case** | one change at a time in prod; the service is built on an engine already proven there | operator, 2026-12-11 |
| D40 | **The CometKiwi margin is 0.0027** (D28's proposal), fixed before TranslateGemma FP8's deciding run. At it LMT-60 (lower95 +0.0012), MiLMMT (+0.0002) and qwen4-max (+0.0032) pass on `tr_episodes_v3`; FP8 (-0.0027) sits on the line (6 of 8 bootstrap seeds fail), so v3 cannot decide it | the margin changes only FP8's verdict; set first, it is not chosen to fit the result | operator, 2026-12-11 |
| D41 | **D32 corrected: CometKiwi takes no document context.** It is a `unified_metric` model; the library's `enable_context` exists only for the regression models (reference-based COMET, avg pooling), and CometKiwi's falls through to a warning. Goal 2's measures: MetricX-24 QE over windows of 2-3 consecutive units, **descriptive only** (it was TranslateGemma's RL reward, D30); the term-consistency ratio (§8.1; production TranslateGemma .958 over 261 repeated names in the nine episodes); and the judge once validated (D33), which decides | D32 named a capability the library lacks; MetricX favours one arm, so it cannot rank them | agent's error, corrected; operator, 2026-12-11 |
| D42 | **One DGX window runs TranslateGemma FP8, LMT-60 and MiLMMT on the nine whole episodes** (`tr_episodes_whole_v1`, 608 units), one after another, and measures FP8's memory. It settles FP8 (about twice v3's units, and a real line-failure rate) and gives goal 2 its three local arms in one llama-vision outage. If FP8's memory saving is small, FP8 is dropped whatever its quality | FP8's point is memory, never measured; two windows would cost two outages | advisor; operator, 2026-12-11 |
| D42a | **The D42 window's result (2026-12-11, 608 units, CometKiwi paired against production's own translation, .8238, margin 0.0027):** MiLMMT .8296, +0.0058 (lower95 +0.0036), rules .9967, term consistency .962; LMT-60 .8266, +0.0028 (+0.0011), rules 1.0, .958; TranslateGemma FP8 .8235, -0.0003 (-0.0015, non-inferior), rules .9984 (one Italian unit it fails every time), .965, weights 12.46 GiB against bf16's 23.31 (infra's reading; vLLM reserves at start, so the footprint does not grow with load). Production .958. All three pass; MiLMMT and LMT-60 are better, not only no worse. Not yet: MetricX windows (D41) and the judge (D33) | `translation-bakeoff` f6b6404, `docs/scores/paired/kiwi_whole_v1.json` | measured |
| D42b | **TranslateGemma FP8 is production's translation engine: a full switch, no canary** (D35 superseded for this swap). FP8 takes bf16's place as `vllm-translate` on the DGX's :8005, under the same served name (`google/translategemma-12b-it`), so the gateway's `/v1/translate/v1/*` pass-through and the pipeline's `translate_api_base` and `translate_model` do not change. bf16 stays on standby (its compose kept), and rollback is starting it again in FP8's place. Reprocessing earlier episodes is decided later, once international feeds are in. The judge (D33) still runs as a check. MiLMMT, the quality leader, stays the next candidate | the operator, 2026-12-11: no international feeds yet, so a canary has nothing to split; the same model at half the weight memory, quality no worse (D42a) | operator, 2026-12-11 |
| D43 | **DeepL stays as it is:** no paid quota for it. It is a reference point (CometKiwi .829 on 273 units), not a candidate | | operator, 2026-12-11 |
| D44 | **`translate-cloud`'s model is chosen when the service is built** (RFC-0018 §7), after the swap in prod; qwen4-max is the natural pick, the best cloud arm here | not needed before D39's second step | operator, 2026-12-11 |

**The revised order, cheapest first:**

1. These records ($0, done).
2. TranslateGemma (prod) on `tr_flores_packed_v1` and `tr_europarl_packed_v1`, then paired reference-based chrF and COMET
   against LMT-60's runs on the same items ($0, about an hour): it decides whether LMT-60's MetricX deficit is style or
   adequacy.
3. Document-context CometKiwi and the term-consistency ratio over the nine whole episodes: TranslateGemma from
   production's own ledger at $0, the candidates in a window.
4. D27 (TranslateGemma FP8) on v3 and the hard set, in the window open now if infra and the operator agree; the hard
   set finished for TranslateGemma and MiLMMT.
5. The judge, validated as D33, then the disagreement set.
6. The engine decided for the podcasts, its first use case (D35), shipped there by canary, then swapped in prod and
   left to run (D39); the Orrery sets meanwhile.
7. Then the service (RFC-0018), the second use case: other agents use the engine from their own harnesses.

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
- Anything at the document level (§6-§8): no measure of consistency, reference or flow across units exists yet.
- Out-of-English translation (Orrery) and the candidates' support for Orrery's other eight locales.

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
- 2026-12-11 — MetricX QE on v3 puts LMT-60 behind the references too, unlike CometKiwi (see the results). The
  operator: no shadow mode; the engine is to serve other projects (Orrery, the chat); add Orrery's pages and more
  feeds and topics; and how is the whole document judged, not only its paragraphs. Stage 3 (§6-§12) drafted for the
  advisor's review.
- 2026-12-11 — The advisor (Fable 5.1) reviewed stage 2, stage 3 and RFC-0018; its numbers were checked
  (`scripts/gap_by_length.py` reproduces the MetricX table; the no-fallback rule is in `infra/litellm/config.yaml`).
  The operator accepted the review, asked for TranslateGemma FP8 at once, for noise and margin to be separated, and
  said Orrery's translations are Claude's, a perspective to compare with end to end, not a hard judgment (§14).
