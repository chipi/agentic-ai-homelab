# RFC-0015 — The vision model bake-off: how we evaluate the image reader

**Status:** Accepted (operator, 2026-12-09; drafted 2026-12-08).
**Relates to:** [RFC-0013](RFC-0013-chat-model-bakeoff.md) (the chat bake-off; this RFC follows its sections and
its method, for images), [RFC-0014](RFC-0014-chat-baseline-tuning.md) (tuning a baseline before a bake-off),
[`infra/vllm/vision/`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/vllm/vision) (today's image
reader on the DGX), [eval-harness](https://github.com/chipi/eval-harness) (the tool).

## Motivation

The chat route reads images through LiteLLM's `vision` alias. Since 2026-12-08 that is gemma4:12b on llama.cpp on
the DGX, in prod mode beside prod-vllm, translate and the speech services. It moved there from the X3, whose GPU
failed on 2026-12-07. Nobody chose it by an evaluation: it was the model the X3 already had.

What the operator needs most from it is reading small print in their own photos: labels, receipts, screenshots,
documents (operator, 2026-12-08: "I need the model to really read small print well"). A first look on 20
questions about the operator's photos showed how much the settings alone change:

| Setting (gemma4:12b, thinking off) | Right of 20 | Seconds per question |
|---|---|---|
| 280 image tokens (llama.cpp's default), temperature 1.0 | 11 | 0.9 |
| 560 image tokens | 15 | 0.7 |
| 1120 image tokens, temperature 0 (live since 2026-12-08) | 16 | 0.5 |
| the same with thinking on | 17 | 11.6 |

Row 3 changes two things against row 2: the image tokens (560 to 1120) and the temperature (1.0 to 0). The table
cannot say which one gave the point. The ladder in §5 separates them. Twenty questions also cannot tell 15 from 16.

Google's own report gives the same picture for the 12B: InfographicVQA 58.7 at 280 image tokens and 88.4 at
1120. Twenty questions are not a measurement, though. So the operator wants what RFC-0013 built for chat:

1. a standard way to evaluate an image reader, which any later candidate goes through unchanged;
2. its first use: today's reader as the baseline, then its settings, then other models.

## What is decided already (operator, 2026-12-08)

- **Its own project, after the chat bake-off in priority,** with the same method as RFC-0013.
- **The use case is reading what is in a photo,** small print first: labels, receipts, documents, screenshots,
  scenes. Describing a scene matters less.
- **Where it runs:** the DGX in prod mode, beside the other services, about 10 GiB. An out-of-memory froze the
  DGX once (#63), so memory is a guard, not a preference.
- **The reader serves the chat route** through LiteLLM, with the cloud reader (`vision-cloud`, Qwen3.8-Flash) as
  its fallback.
- **The context is sized to the use case:** 4k tokens, one image at up to 1120 tokens plus the answer.

Decided at the walk-through (operator, 2026-12-09):

- **The memory guard follows prod mode's free room,** measured in stage 2, not a fixed 12 GiB.
- **Thinking stays off** on the live reader; thinking on is one arm of the settings ladder.
- **References from the Alibaba plan, if calibration confirms them:** qwen4-max and deepseek-v4.1-flash ($0),
  checked against paid frontier models first (§5, stage 1b). Paid calls are capped at $15 on the project's key.

## Proposal

### 1. One project, outside this repo

`chipi/vision-bakeoff` (private), an eval-harness project laid out like chipi/chat-bakeoff:

- an adapter that sends one image and one question to a LiteLLM alias and scores the answer by rule;
- `data/` (datasets, systems, goals, labels, runs);
- the same pinning: eval-harness `main` (0.9), recorded per run.

This repo keeps the design (this RFC) and a results summary under `docs/reference/`.

### 2. One goal, several datasets, two phases

One goal, `image_reading`: answer a question about an image from what is visible in it, without inventing what
is not. The datasets are its parts, each scored by its own rule; they are read separately and together.

**Phase 1, public data only.** Each set is sampled with a fixed seed, and scored the way the published runners
(lmms-eval, VLMEvalKit) score it, so our numbers can be set beside published ones.

| Dataset (Hugging Face) | Split, items | Why | Rule |
|---|---|---|---|
| OCRBench v1 (`echo840/OCRBench`) | test, 200 of 1000, stratified: scene text, documents, key information extraction, text recognition (no handwritten maths) | the standard reading test for vision models; published scores to compare (Qwen2.5-VL-7B: 864/1000) | an answer is right when a reference answer is inside it, case-insensitive |
| TextVQA (`lmms-lab/textvqa`) | validation, 200 of 5000 | text in everyday photos: signs, products, labels | VQA accuracy over 10 human answers, EvalAI's normaliser |
| OCRBench v2 (`ling99/OCRBench_v2`), English slices | test, 150: fine-grained text recognition, key information extraction (SROIE, POIE, receipts), text counting | small and dense print, receipts, product labels | the official per-type rule |
| InfographicVQA (`lmms-lab/DocVQA`, config `InfographicVQA`) | validation, 150 of 2801 | the resolution-sensitive set: Google's 280 to 1120 token effect (58.7 to 88.4) was reported on it | ANLS at 0.5 |
| A high-resolution set: HRBench or MME-RealWorld's OCR subset | 100, chosen when the project is built | large images where small print is a few pixels; TextVQA's images are low-resolution, not small print | the set's own rule |
| ScreenQA | 100 | screenshots, which the operator photographs and the other sets hardly hold | the set's own rule |
| DocVQA (`lmms-lab/DocVQA`, config `DocVQA`) | validation, 150 of 5349 | documents and screenshots | ANLS at 0.5 |
| POPE (`lmms-lab/POPE`) | test, 150 of 9000, stratified over its three subsets | invention: does the model say an object is there when it is not | accuracy, plus the share of "yes" answers |

- **Context sets, run and shown but not deciding:** ChartQA (100, `lmms-lab/ChartQA` test, 2500 rows). Charts are not the operator's use case.
- **Every Hugging Face id above is "verified at build":** the id, the split, the licence and the item count are
  checked when the project is built, and the table is corrected here if one is wrong. The high-resolution and
  ScreenQA rows are named by family because their ids are not yet checked. Checked 2026-12-09: OCRBench v1
  (1000 rows, 100 of them handwritten maths, so 200 of 900), TextVQA (5000), DocVQA (5349) and POPE (9000, 3000
  per category; items keyed by `id`, since `question_id` repeats across categories) are as written;
  `lmms-lab/InfographicsVQA` does not exist, the set is the `InfographicVQA` config of `lmms-lab/DocVQA` (2801);
  every repo has a parquet conversion.
- **All slices are English.** If the operator's labels and receipts are not, MTVQA (a multilingual text VQA set)
  is phase 2 context.
- **Licences:** DocVQA's documents are for research use. All of this stays in the private repo and is never
  redistributed. The licences are checked and recorded per dataset when the project is built. On the Hub
  (2026-12-09), `lmms-lab/DocVQA`'s card says apache-2.0, which covers the packaging, not the documents' own
  research-use terms, so the stricter reading stands; OCRBench, TextVQA, POPE and `lmms-lab/ChartQA` state no
  licence on their cards (the original `ahmed-masry/ChartQA` is GPL-3.0). Images stay out of git either way:
  gitignored, pinned by sha256 in a committed manifest, rebuilt from the pinned Hub commit (operator,
  2026-12-09).
- **Not reading what is not there:** no public set asks for "the text is unreadable". POPE covers invention of
  objects; phase 2 adds the operator's own unreadable cases.

**Phase 2, the operator's own photos, later:** the 20 questions of 2026-12-08 grow to a set of the operator's
photos with written answers. They stay in the private repo. They hold personal details (a service tag, a
location), so they are never shared or pushed anywhere public.

### 3. Scoring

- **By rule, no judge model.** Every phase 1 set has a written right answer and a published rule: substring
  match, ANLS, VQA accuracy, yes/no. The rules are copied from lmms-eval, with the source named in the code.
  This is cheaper and steadier than a judge, and needs no judge validation.
- **The prompt suffix of each set** is the runners' own ("Answer the question using a single word or phrase."),
  so answers are short and comparable. It is not the production prompt, so a subset (50 items from the deciding
  sets) also runs with no suffix, the way the chat route asks. Stage 2's Open WebUI check uses that condition,
  or it cannot give the same answers.
- **Two caveats on rule scoring:**
  - The substring rule rewards dumping all the text in the image. The answer length (characters) is recorded
    per item, and a strict-match variant (the normalised answer equals a reference) is reported beside it.
  - A gap that shows only under the substring rule, with longer answers, is not a reading gain.
- **Repeats:** 3 for each arm, as in RFC-0013. At temperature 0 they are copies of one answer, not independent
  samples; they check that the server is steady. The items are the evidence, and §6 compares arms item by item.

### 4. What is measured besides quality

| Measure | How | Why |
|---|---|---|
| Host memory drop | the host's `MemAvailable` (`/proc/meminfo`) before load and after load at idle (steady), and its lowest value during image ingest at `-ub 2048` (peak) | the guard. GB10's GPU and CPU share one memory, so summing `nvidia-smi` and resident memory counts the same pages twice. The OOM freeze (#63) was the host running out |
| Resident growth | llama-server's RSS at the start and at the end of the run, and its slope | a leak or cache growth shows only across many images; it grew 1.5 to 3.0 GiB over 60 images at 1120 tokens |
| Seconds per image | per item, median and 90th percentile | a reader that answers in 1 s and one in 12 s are different products |
| Concurrent load | the number of other requests in flight on the DGX at each item, per item in `Result.extra` | prod mode cannot be made idle, so an item that met load is marked instead |
| Image tokens | the prompt tokens per item | the setting that drives both accuracy and memory |
| No-answer rate | the share of answers that are empty, a refusal or a stop at the length cap | a reader that declines the hard items looks accurate on the others |
| Cost | hosted arms only, capped with `EVAL_MAX_COST_USD` and the key | references are not free |

Memory is a guard here, not the denominator as in RFC-0013: the choice is the best reader that fits the room
prod mode leaves, and there is no band of sizes to trade quality against.

**The deployment fingerprint** (RFC-0013 made the same promise and did not keep it: every chat-bakeoff run has
`deployment.server`, `weights.digest` and `where.machine` null, and only the alias name tells the X3 and DGX arms
apart). The server's settings go in the system's `deployment.server_settings`, so the run's fingerprint changes
when they do:

- the llama.cpp image digest;
- the model's blob digest and the mmproj's blob digest;
- `--image-max-tokens`, `-c`, `-b` and `-ub`, `-np`;
- `--temp` and the thinking flag;
- `--cache-ram` and `--ctx-checkpoints`;
- the chat template's source.

**Stage 2's exit criterion:** the run's `deployment` names every item above. A run with a null deployment is not
a baseline and cannot be promoted.

### 5. Arms

- **The baseline:** gemma4:12b as it runs (Ollama's Q4 file, 1120 image tokens, temperature 0, thinking off, 4k
  context), through a `visionbake-*` alias that points at the DGX's :8006 and nothing else.
- **Its settings, as RFC-0014 did for chat,** one change per arm, up and down:
  - down: the default 280 image tokens; temperature 1.0 (each alone, so the 20-question table is measured on
    the full sets and row 3 is split);
  - up: thinking on; 560 image tokens; a Q6 or Q8 weights file if it fits the memory guard;
  - the projector (mmproj) at higher precision. The file today is the Ollama blob
    `sha256-0cb0cd0a5c499d92942caa22fe5abb98f6e8874868d590e2b094ece4ac8e6d28`. Its precision is not stated
    anywhere we found; it is read from the file's GGUF header when the project is built, and the arm is named
    for the file it uses.
- **Other models of the same size** (pilot first, then full runs):
  - Qwen3-VL-8B;
  - Qwen2.5-VL-7B;
  - MiniCPM-V 4.5;
  - InternVL3.5-8B;
  - Gemma 4 E4B (smaller).

  Each runs in the same llama.cpp image if it supports the model, at the same context.
- **Hosted references,** the ceiling and the label check, run once: two models from the Alibaba plan, qwen4-max
  and deepseek-v4.1-flash ($0, two families). A first probe (2026-12-09, one synthetic label, 12-point print,
  "Batch K19-0448") was read right by both, by qwen3.8-max and, as a sentence, by qwen3.7-plus; qwen3.8-flash
  answered X19-0448 and qwen3.6-flash XJ9-0448; deepseek-v4-flash-0731 said "Unknown"; glm-5.4 answered nothing;
  glm-5.3 and qwen3.7-max take no images. One image says which models accept images, not how they rank.
- **Today's cloud fallback is an arm:** qwen3.8-flash (`vision-cloud`) runs like a candidate, since it misread
  the probe.
- **Calibration of the references (stage 1b):** before the baseline, a pilot of about 120 items (about 15 per
  deciding and guard set) runs on the two plan references, three paid frontier models (one each from Anthropic,
  Google and OpenAI, the vendors' current flagships, via OpenRouter on the dev LiteLLM), the local baseline and
  qwen3.8-flash. Written before the run, the plan pair is accepted as the references when:
  - each scores within 5 points of the best paid model on the small-print composite;
  - on the items where all three paid models agree, each agrees with them on at least 90%;
  - together they flag the items every paid model fails (bad labels or unreadable images).

  A plan model that fails is replaced by the best paid model for the full runs (about 1,200 items, $10 to 20).
  120 items show whether the plan pair is near the frontier, not small gaps between them. The paid models'
  image path (OpenRouter may resize) is checked as in stage 2.
- **Where they run:** the DGX in prod mode, one arm at a time, on port :8006 in place of the live reader.
  While an arm that is not the live reader runs, images go to the cloud fallback. Runs happen in the day, never
  in the nightly's window.

### 6. The decision rule

- **Gaps are paired per-item differences,** arm minus baseline on the same items, bootstrapped over items with a
  95% interval. The baseline's spread cannot set a margin: three repeats at temperature 0 are copies, so the
  spread is 0 by construction, and "better on OCRBench" would be undefined.
  - **To replace the baseline,** an arm needs the interval's lower bound above 0 on the small-print composite:
    OCRBench v1, the OCRBench v2 slices, TextVQA, InfographicVQA and the high-resolution set.
  - **On every other set** (DocVQA, ScreenQA, POPE), the interval's upper bound of the loss must stay within
    the margin (non-inferiority). The margin is set from the references' gap to the baseline, before the
    candidates run.
- **Guards** (an arm outside them is out):
  - the host's `MemAvailable` drop, steady, ≤ 12 GiB, and its peak during image ingest within what prod mode
    leaves free (the number is set from the DGX's budget when stage 2 measures it);
  - resident growth across the run: no growth that would pass the budget at ten times the run's length;
  - p90 seconds per image within the chat route's timeout for the vision alias (the number is read from the
    LiteLLM config at build), with the concurrent load of each item recorded; no median guard, because prod
    mode cannot be made idle;
  - no worse than the baseline on POPE (accuracy and the yes share);
  - a no-answer rate no higher than the baseline's by more than the margin.
- **Among the arms that pass:** the best on small print; on a tie, the least memory.

### 7. Stages

1. **Build the project:** the repo, the adapter, the sets frozen, the scoring rules with tests against the
   runners' own examples.
   1. **Calibrate the references (1b):** the pilot of §5 on the plan pair, the paid models, the baseline and
      qwen3.8-flash; the references for the full runs are fixed by its written rule.
2. **Baseline,** 3 repeats, and the hosted references once. It is trusted when:
   1. the datasets are frozen and committed;
   2. every item is passed by at least one hosted reference (an item nobody passes is a bad label or a bad
      image), and the references score above the baseline (otherwise the items do not discriminate);
   3. `evh rank-stability` has been read: whether the items are enough for the decision;
   4. memory and speed are recorded by the guards' instruments (§4);
   5. the run's `deployment` fingerprint is complete (§4); a null one is not a baseline;
   6. the image path through Open WebUI is checked: three items sent through the UI give the same answers as
      the adapter, and the image's dimensions and bytes that reach llama-server (from its request log or a
      capture) are compared with the original. Open WebUI or LiteLLM may downscale or re-encode a photo before
      llama-server sees it, which for small print would outweigh any model difference.
3. **Settings ladder** on the baseline model, one change at a time, as RFC-0014.
4. **Candidates:** the pilot (20 items a set), then full runs for the ones that pass.
5. **Decide and change:** the chosen model and settings go into `infra/vllm/vision/`; the decision in an ADR.
6. **Monitor:** see §8.

### 8. After the decision: monitoring

The loop is RFC-0013 §8's: capture, score, watch, grow the dataset. Two differences for images:

- **Captured images are personal** (labels, receipts, a service tag, a location). They are not copied into a
  repo. The captures stay on the DGX or the mini and are scrubbed of what the scrubber can find.
- **Production answers have no written right answer.** Scoring them needs the operator's ratings of a sample,
  so the watch starts with the operator's ratings and the 20 questions' growth into phase 2, not with a rule.

Cheaper signals need no labels: the no-answer rate, answer length and seconds per image from Langfuse.

## Open questions

1. **Sizes:** 200/200/150/150/150/150 items to start, plus 100 each for the high-resolution set and ScreenQA.
   At p of about 0.8, one arm's 95% half-width is ±5.5 points at 200 items and ±6.4 at 150. So 200 items detect
   a gap of about 6 points and 150 items about 7; smaller gaps need more items. A 200-of-1000 OCRBench sample
   makes the published 864/1000 a sanity check, not a comparison. Paired differences (§6) are tighter than
   these, because the same items cancel difficulty; `rank-stability` shows by how much.
2. ~~The memory guard~~: decided, prod mode's free room (2026-12-09).
3. ~~The hosted cap~~: decided, $15 on the project's key for the paid models; the plan models are $0.
4. ~~The second hosted reference~~: decided, the plan pair after calibration (2026-12-09).

## Alternatives considered

- **Reusing chat-bakeoff's `image_qa` goal (C5):** that goal asks whether the chat route answers image questions
  well, with the text model in the loop. This bake-off asks which reader to run, with many more items; it scores
  the reader alone.
- **Running lmms-eval or VLMEvalKit directly:** comparable numbers out of the box, but no paired tests,
  fingerprints, baselines or decision record. We copy their prompts and scoring rules into eval-harness instead.
- **A judge model:** not needed where every item has a written answer and a published rule.

## Discussion

- 2026-12-08 — Drafted by the homelab session after the operator asked for a deep look at the vision setup and
  "the same RFC as for chat".
- 2026-12-08 — Reviewed by the advisor (Fable 5.1); taken in: the deployment fingerprint and its stage 2 exit
  criterion, paired per-item differences with bootstrap intervals instead of a spread that is zero, the power
  numbers corrected, the image path through Open WebUI checked in stage 2, the ladder down as well as up (280
  tokens, temperature 1.0) with the mmproj named by its digest, InfographicVQA deciding with a high-resolution set
  and ScreenQA added, scoring caveats (answer length, strict match, a no-suffix subset), the guards rewritten
  (host `MemAvailable`, resident growth, p90, concurrent load, no-answer rate), and RFC-0013's missing parts
  (passed-by-a-reference, rank-stability, §8 monitoring).
- 2026-12-09 — Walked through with the operator and accepted: the memory guard from prod mode's free room,
  thinking off with thinking on as a ladder arm, the references from the Alibaba plan after a calibration round
  against paid frontier models ($15 cap), and qwen3.8-flash measured as an arm.
- 2026-12-09 — Stage 1 begun: chipi/vision-bakeoff (private) with the rule scorers, the `hfvision` source and
  the adapter (25 tests); the `vision-bakeoff` key and seven `visionbake-*` aliases on the dev gateway. A probe
  through the gateway found the live reader thinking on every image: the chat route sends no template switch, and
  llama.cpp's default is on (10 s and 277 tokens for an 8-character answer; 0.4 s with thinking off). On the
  operator's go, `--reasoning off` is now the server's default (`infra/vllm/vision`, restarted 16:51Z); thinking
  on stays a ladder arm. So the 20-question table above was measured with thinking off, which the chat route was
  not getting until today.
- 2026-12-09 — Stage 1b done: the calibration ran as its own goal in eval-harness (`reference_calibration`, round
  r1 on 120 items; chipi/vision-bakeoff `docs/calibration.md` and `docs/calibration-r1/`, with catalog
  screenshots). Small-print composite / all 120 items:
  - Gemini 4 Argon 0.885 / 0.900;
  - qwen4-max 0.851 / 0.896;
  - qwen3.8-flash 0.846 / 0.856;
  - deepseek-v4.1-flash 0.831 / 0.867;
  - GPT-6.2 Astra 0.809 / 0.870;
  - Claude Fable 5.2 0.807 / 0.861;
  - Gemma 4 12B, the live reader, 0.688 / 0.772.

  The written rule accepted qwen4-max and missed deepseek-v4.1-flash by 0.004 (less than one item). The operator
  accepted both as the references ($0), since no two hosted readers differ on 120 items: 0 of 15 pairs
  distinguishable, and the detectable margin is about 0.10 against the rule's 0.05. The live fallback refuses
  images over 3.2 MB and some content. Paid spend: $5.51.
- 2026-12-10 — Stage 2 runs done (chipi/vision-bakeoff `docs/stage2/`): the baseline (3 repeats) and both
  references on the nine sets, $0.
  - **The baseline trails on every deciding set.** qwen4-max is ahead of Gemma by 0.10–0.30 on OCRBench v1 and v2,
    TextVQA, InfographicVQA and MME. The two tie on DocVQA (0.966 against 0.968).
  - **Condition 2:** 109 of 1,300 items were passed by neither reference. A review opened every image (two reviewers,
    three verdicts checked by hand):
    - 55 are scoring artifacts under the published rules;
    - 24 have a wrong gold answer;
    - 16 are references' misreadings (qwen4-max once answered in Russian);
    - 8 are hard;
    - 6 are unanswerable from the image.
  - **The operator's calls (2026-12-10):**
    - The 30 wrong or unanswerable items are dropped in `vis_<set>_v2` (DocVQA lost none), and the v1 runs are
      re-scored against v2 for $0.
    - The rules stay as published. One example: OCRBench v2's golds carry a literal `\n` between lines, which
      lmms-eval scores as is.
  - **No-suffix check:** asked the way chat asks, Gemma's `correct` drops by 0.366 (50 items, p < 0.0001). Its
    answers grow by 84 characters, and on the items it lost, at least one accepted answer appears inside the long
    answer. The rules can't score a sentence, so the Open WebUI check compares answer content, not scores.
  - **Memory:** the DGX's free memory fell from 15.35 to 10.31 GiB, and the reader's resident memory rose from 2.53
    to 3.81 GiB, peaking at the end of the run.
  - **Still open for stage 2:**
    - the Open WebUI image path;
    - quantization and precision, null in the deployment fingerprint;
    - the harness's `dirty: true` on the runs (recorded commit de165aea against the pin 84ae3472), not explained.
      The translation bake-off found the same flag came from committing run files while runs were still writing
      ([RFC-0017](https://github.com/chipi/translation-service/blob/main/docs/rfc/RFC-0017-translation-bakeoff-stage2.md), now in chipi/translation-service); whether that is the cause here is not checked.
- 2026-12-10 — Later the same day:
  - **The goal points at the v2 sets** (operator: "Repoint goal to v2"); the references' v2 scores come from the v1
    runs re-scored, and their run-to-run spread from repeats (chipi/vision-bakeoff `docs/stage2/references-repeat-v1-v2.txt`).
  - **Housekeeping (operator: "delete what we don't need"):** the 24 GB MME cache deleted, the catalog server stopped.
  - **DGX order (operator):** ingestion's translation test first, then the translation bake-off's baseline (operator,
    later the same day), then Gemma's v2 run (3 repeats, 8 sets, with the DGX memory log), then ingestion's top-up.
    Gemma's v2 run started 16:31Z.
- 2026-12-10 — Reviewed by the advisor (Fable 5.1) after stage 2; the operator: "fix it all". Recorded here:
  - **Trust condition 2 is not met as written,** and the RFC said only "the two tie" on DocVQA. On the v2 sets
    (chipi/vision-bakeoff `docs/stage2/trust-condition-2-v2.txt`), the references' gap to Gemma is: DocVQA +0.002
    (qwen4-max) and −0.062 (deepseek-v4.1-flash); ScreenQA +0.077 and −0.012; POPE +0.113 and +0.035. So "the
    references' gap" cannot set the non-inferiority margin (§6): one gap is 0.002, two are negative. With Gemma at
    0.966, DocVQA can only lose candidates, never choose one.
  - **The margin (§6) is open, and it is the operator's call:** one fixed absolute margin per guard set (DocVQA,
    ScreenQA, POPE), written here before any candidate runs.
  - **The v2 drop is model-filtered,** and its provenance belongs on record. Two model reviewers (Claude Sonnet)
    were shown each reader's answer and score (`scripts/stage2_review_packet.py`), so most bad-label verdicts read
    "all three readers said X"; 3 of 24 were checked by hand. Only items both references failed were reviewed, so
    the drop lifts the references more than Gemma (POPE: qwen4-max 0.927 to 0.979, Gemma 0.820 to 0.866), and it
    removes 8 of POPE's "gold yes, model said no" items. For candidate against baseline, the drop is symmetric and
    the tests are paired; for the margin, and for comparison with published numbers (§2), it is not. **The v2 sets
    are not comparable with published numbers.**
  - **No-suffix (§3):** `correct` is not valid without the prompt suffix (a scoring artifact of long answers: on the
    19 items Gemma lost, the reference appears inside its answer). The 50 items (`data/items/nosuffix50.txt`) come
    from the calibration pilot, not the `vis_` sets as §3 says. Every candidate that reaches full runs repeats this
    check, scored by reference-in-answer (`scripts/nosuffix_compare.py`).
  - **The memory guard (§4) gets a number:** the lowest MemAvailable seen under prod load, 8.64 GiB (16:58Z today,
    during Gemma's v2 run; the translation baseline's low was 8.89 GiB). The room prod mode leaves moved about 6 GiB
    between 2026-12-09 and today, so the guard is set from the lowest value seen, not from one day. Gemma's resident
    memory plateaued at 3.1-3.3 GiB in the v2 run: not a leak.
  - **Gemma's v2 run is mostly redundant** (the v1 runs re-score on v2 for $0, and the fingerprint still lacks
    quantization and precision); it is kept for a second memory log. The GGUF header is read before the candidate
    ladder.
  - **Trust conditions 3 (rank stability) and 6 (the Open WebUI image path, three items) are not met;** both come
    before the first candidate.
  - **Decisions taken and not recorded until now:**
    - the high-resolution set is MME-RealWorld's `ocr_cc` part;
    - ScreenQA is `bevaya/RICO-ScreenQA-Short`, its SQuAD F1 recorded as `correct`;
    - MME uses the authors' rule, commas included (operator, 2026-12-09);
    - every arm gets `max_tokens` 2000;
    - nltk's 2,000-character edit-distance guard is lifted (inputs are bounded by `max_tokens`);
    - trust condition 2 counts an item as passed at `correct` ≥ 0.5;
    - the 109-item review's reviewers were models;
    - the references ran twice, not once (v1 and the repeat), with qwen4-max's spread up to 0.052 (ChartQA).
  - **Cheapest path:**
    1. The margins and these records, today ($0).
    2. The GGUF header and the Open WebUI check (minutes).
    3. The candidates, 1 repeat each plus a 20-item steadiness check (repeats at temperature 0 are copies, §3), with
       ChartQA skipped for candidates, the temperature-1.0 arm cut, the 280-token arm on InfographicVQA only, and
       Qwen2.5-VL only if Qwen3-VL fails to load.

    To be accepted by the operator as an amendment.
