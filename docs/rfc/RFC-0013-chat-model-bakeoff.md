# RFC-0013 — The chat model bake-off: how we evaluate chat models

**Status:** Accepted (operator, 2026-12-04; amended 2026-12-08 and 2026-12-10, see Discussion). Work has run under it since 2026-12-04.
**Update 2026-12-08:** the X3's GPU failed on 2026-12-07, and the chat route now runs on the DGX's prod-vllm.
The baseline is redefined (§6, §7) and server settings are part of every arm (§4); see the dated notes and §9.
The text that records the 2026-12-04 decisions is kept as it was.

**Relates to:** [the X3 chat model reference](../reference/x3-chat-model.md) (stages 1–2: what runs, the use
cases, the decisions this RFC builds on), [RFC-0008](RFC-0008-x3-local-assistant.md) (the assistant; its model
"is not chosen on an eval"), [x3-assistant-evals](../wip/x3-assistant-evals.md) (goals G1–G8 and what the
November UI runs taught), [eval-harness](https://github.com/chipi/eval-harness) (the tool), the coding bake-offs
(`provider-bakeoff/`, chipi/harness-bakeoff).

## Motivation

The operator's chat runs on Qwen3-30B-A3B-Instruct-2507 at 4-bit (25 GB held), plus gemma4:12b as the image
reader (about 10 GB). Neither was chosen by an evaluation.

Newer models exist: Qwen4, newer Qwen3 builds, and ten more already downloaded on the X3. Each can run on more
than one runtime: Ollama or llama.cpp 1.x. The goal is to replace daily ChatGPT use with a local model, at the
least memory that does the job.

So the operator wants two things:

1. A standard way to evaluate a chat model, which any later candidate goes through unchanged.
2. Its first use: today's model as the baseline, then the candidates, compared and decided.

## What is decided already (operator, 2026-12-04)

From [the reference](../reference/x3-chat-model.md); this RFC does not reopen them.

- **Use cases.**
  - Primary:
    - U1, the second brain: tools over library, docs and tasks;
    - U2, ops chat: tools over the homelab's status;
    - C1–C5, everyday chat: conversation, writing, summarising a document, web, images.
  - Secondary: U3 briefing, U4 judge, U5 panel descriptions, U6 Home Assist.
  - Later, once built: U7 Slack as a chat window, U8 the note taker.
- **The measure is value per GB held.** The band is 8–32 GB, for a 64 GB machine, as a target; the guard allows up to 38 GB (§6). A smaller model that comes
  close wins over a bigger one that is a little better. Context is sized to the use cases, not to the model's
  maximum.
- **Arms.**
  - Each local candidate.
  - The same model hosted, to show what local serving costs.
  - Hosted references as the ceiling: the coding bake-off's models (Alibaba's qwen4-max, qwen3.7-plus and
    qwen3.8-flash; Kimi, GLM, DeepSeek).
  - On the finalists, Ollama against llama.cpp on the same file.
- **Images come in two shapes:** one multimodal model, or a text model with a vision model as its tool (the
  team; memory counted together).
- **Tooling:** eval-harness `main` (0.9, work in progress), pinned to the commit of each run. When 0.9 is
  released, the project moves to the release; it keeps following the harness as it evolves (operator).

## Proposal

### 1. One project, outside this repo

The bake-off is an eval-harness project of its own, `chipi/chat-bakeoff` (private), laid out like
chipi/harness-bakeoff:

- an adapter;
- `data/` (datasets, systems, goals, labels, runs);
- fixtures.

eval-harness records the git commit of every run, and the runs and recorded tool answers would flood this
repo's history. This repo keeps the design (this RFC) and the results summary (a page under `docs/reference/`).

### 2. One goal per use case, each with its own dataset; recorded inputs

Each use case is its own eval-harness goal on its own dataset (operator, 2026-12-04). The goals are run and
read independently, and compared across goals afterwards (§6). This replaces the advisor's pooled dataset:

- each use case has its own measure (a fact check, a judge's score, tool use), and a pooled pass rate would
  add numbers that do not mean the same thing;
- each goal has its own arms: only multimodal models and teams on images, only tool-capable models on U1/U2;
- a use case added later (U7 Slack, U8 the note taker) is a new goal, and the existing ones stay as they are;
- the monitoring loop (§8) watches production per use case, so the bake-off's numbers line up with it.

The advisor's statistical point stands: a goal on 20 items detects only a large gap. Each goal says which
margin it can detect, and the goals that decide most (U1, U2) grow first.

**Two phases** (operator, 2026-12-04):

- **Phase 1, a general comparison on public data only.** The operator provides nothing, so their material
  neither has to be produced nor can tilt the result. Each use case becomes the general task it is an instance
  of (U1: retrieval QA with tools; U2: function calling; C1: conversation; C2: writing; C3: long documents;
  C4: answers from web results; C5: image QA). Items, references and judge validation all come from public
  datasets: about 25-55 deciding items a goal, plus every other dataset found as context (`decides: false`:
  floors, ceilings, external runners), because integrating them shows what others compare and gives
  eval-harness a full beta test.
- **Phase 2, the operator's own, later:** the same goals with items from the operator's library, tools,
  documents, photos and Langfuse traces, and the operator's judge ratings; planned after phase 1's results.

The goals, their measures and every dataset are in the project:
[chat-bakeoff docs/design.md](https://github.com/chipi/chat-bakeoff/blob/main/docs/design.md) (private).
Harness findings go to its [harness-feedback.md](https://github.com/chipi/chat-bakeoff/blob/main/docs/harness-feedback.md).

Every arm must see the same world, or a difference between arms is the world moving. Most public sets ship it
(CRAG's pages, a corpus behind MultiHop-RAG and FRAMES); where a set has only questions (SealQA, FreshQA), the
recorder runs the searches once through SearXNG and every arm gets the recording.

- **Replaying tool answers** (phase 1's retrieval and web goals; phase 2's own tools):
  - **How a call matches, per tool:**
    - free-text arguments (a search query): the item's recorded answer for that tool, whatever the wording;
      the arguments are checked against the tool's schema separately;
    - enumerated arguments (a status, a timeline kind): exact match.
  - A call with no match gets "no such result" and counts as a tool error. The answer after it is still scored.
- **Several questions on one document** (C3) are not independent: the items carry `doc_id` and the dataset
  declares `cluster: doc_id`.
- **Items from real use (phase 2):** C1–C3 items come from the operator's own Chat traces in Langfuse (operator,
  2026-12-04), through eval-harness's capture lane: `evh capture --importer langfuse`, then
  `dataset-from-capture` (tutorial 6), with the operator's pick of which to keep. The same lane feeds the
  monitoring loop (§8).
- **Size:** 25-55 deciding items a goal to start. Statistical power comes from items: `evh rank-stability` after the
  baseline shows whether a goal's items are enough, and a goal grows where its decision is close.

### 3. Scoring

| Kind | Datasets | How |
|---|---|---|
| Facts | U1, U2, C4, C5 | each item has its expected facts, derived by rule from the recording (as `run-evalset.mjs` does) or written once. Pass when every fact is present and nothing contradicts it. Numbers have a tolerance. |
| Tool use | U1, U2, C4 | from the replay log: right tool, valid arguments, no repeated identical call, no answer after a failed call that claims success |
| Faithfulness | C3 | every claim in the answer is supported by the document; a judge checks claim by claim (U1 and C4 facts are already checked by rule) |
| Quality | C1, C2, C3 | a judge with a written rubric per goal (helpful, correct, follows the brief's length and tone, says when it does not know) |

- **How scores reach the harness:** the adapter's output is a JSON record: the answer, the replay log and the
  timings. `score()` parses it, as harness-bakeoff's adapter does. Time to first token, tokens per second,
  tool errors and memory go in `Result.extra` as per-item metrics.
- **The judge:**
  - Two hosted judges, of families that are not arms (Claude and Gemini are the candidates), through LiteLLM
    on their own capped key. Nearly every open family is an arm, so "a different family" has to be named.
  - Grade mode, each rubric dimension scored on [0, 1].
  - Phase 1: `evh judge-validate` runs each judge against public human labels (SummEdits, RAGTruth and
    FaithBench for faithfulness, MT-Bench human judgments for quality, AbstentionBench's validated judge for
    abstention): agreement per dimension, position and noise checks. Phase 2 adds the operator's 30 ratings.
    `judge-score` refuses a judge without validation (G5: the November judge was inconsistent).
- **Repeats:** every arm runs 3 times, a check that the spread is small. At temperature 0 repeats are near
  copies, not independent samples, so they are not evidence; items are.

### 4. What is measured besides quality

| Measure | How | Why |
|---|---|---|
| Memory held (GB) | one instrument for every local arm, on either runtime: the GPU's GTT use (`mem_info_gtt_used`) plus the server's resident memory, after load at idle and at the peak of the longest item. A separate line: the model file's pages in the page cache (`fincore`) | the ranking's denominator |
| Time to first token | streamed calls, median and 90th percentile per goal, from a quiet-window run (below) | a chat that answers in 2 s and one in 15 s are different products |
| Tokens per second | generation rate, median, quiet window | the same |
| Context | one fixed context per goal, the same for every arm (the smallest that fits the goal's longest item) | memory is comparable only at the same context |
| Cost | hosted arms only, per run; capped with `EVAL_MAX_COST_USD` as well as the key | references are not free |

- **Page cache counts** (operator, 2026-12-04). Qwen4 reads its 14 GB n-gram table from disk on demand; on
  the X3 the GPU and the page cache share one memory, so a file kept in cache competes with everything else.
- **Fingerprint:** context, parallel slots, KV cache type, flash attention and reasoning mode go in the
  system's `deployment.server_settings`, so the run fingerprint differs when they do. Each system has a
  `warmup()`, so loading the model is not the first item's latency.
- **A null fingerprint cannot be promoted** (2026-12-08). Every chat-bakeoff run so far has
  `deployment.server`, `weights.digest` and `where.machine` null: only the alias name separates the X3 and DGX
  arms. A run whose `deployment` is null or lacks a checklist item below is not a baseline.
- **Server settings checklist** (2026-12-08), filled for every arm and for the baseline:
  - the runtime and its image digest;
  - the weights' repository and revision SHA, or the GGUF digest, the quantisation format, and who made it;
  - the KV cache dtype, and whether its scales are calibrated;
  - the context and the parallel slots;
  - the sampling defaults the server injects: vLLM's `generation_config` and its boot log, Ollama's `/api/show`;
  - the chat template's hash;
  - the reasoning flags and the prompt-cache settings.
- **A check that needs no GPU** (2026-12-08): tokenise one item on each backend (`/tokenize`) and diff the
  results; a different template or tokeniser shows before any run.
- **Load during a run:** concurrent requests on the same GPU are recorded per item in `Result.extra`, so an
  item that met live chat is visible.

### 5. Arms

A system file per arm. The system id names the model, quantisation, runtime, context and prompt version, so
the run's fingerprint shows exactly what differs.

- **Local candidates (8–32 GB):**
  - Already on the X3: qwen3.8:27b (multimodal), gemma4 12b and 31b, gpt-oss:20b, nemotron-3.5 lightning,
    ministral-3:14b, phi4:14b.
  - New, per the table below (sizes from the Hugging Face file listings, 2026-12-04).

| Candidate | Why | Held (expected) | Runtime | Notes |
|---|---|---|---|---|
| **Qwen4-35B-A3B** Q4_K_M (Apache 2.0, 2026-12-04) | the direct successor of today's model; same 3B active; images built in | 21.9 GB resident per the ggml-org card; the file is 36.0 GB | llama.cpp only | its 20B n-gram embedding table (14.1 GB at Q4) stays on disk under `--lazy-mode auto`. On the X3's unified memory the page cache may hold it anyway, so the measured figure decides. The 1.1.1 build has the `qwen4` architecture and `--lazy-mode`; not loaded yet. Ollama support unknown. |
| Qwen4-35B-A3B UD-IQ4_XS (unsloth) | the same model, smaller | ~32 GB file, resident unknown | llama.cpp | only if Q4_K_M is over the band |
| **Gemma 4 26B-A4B** QAT q4_0 (Google) | MoE, 4B active, multimodal, a Google-made 4-bit | 14.4 GB file + 1.2 GB vision | both | the strongest value-per-GB bet on paper |
| Gemma 4 E4B | the smallest useful multimodal Gemma | ~8 GB (as nemotron-3.5-bolt:e4b on the X3: 7.9 GB) | both | a lighter image reader for the team arm |

- **Considered and left out:**
  - Amazon's small open models are not chat models. LAR-9B and LAR-27B are Qwen fine-tunes for coding
    agents (SWE-rebench). ALoDLM-8B is a research diffusion model under CC-BY-NC. Amazon's strands-decider
    models are classifiers.
  - Amazon Ergo 1.0 (1.1T total, 55B active, 626 GB at MXFP4) and Qwen3.8-Flash-Next (180B) are far
    outside the band. Each is a hosted reference where a provider serves it.
  - Qwen4-27B (dense) appears in Transformers code and is not released. It is added when it ships.
- **Image arms:**
  - each multimodal candidate on its own;
  - the team: the chosen text model with the image reader, the same filter prompt as Open WebUI's.
- **Hosted copy:** for the finalist only; one pair answers what local serving costs. On OpenRouter the
  provider is pinned in the alias, or a repeat served by another provider splits the arm.
- **Hosted references:** the ceiling, three, one per family (proposed: qwen4-max on the Alibaba plan, a
  Gemini, a DeepSeek). They run once; they are not candidates.
- **Runtimes:** the incumbent runs on both runtimes before any candidate (changed 2026-12-08; 2026-12-04's text
  was "only the finalists"). A runtime is a setting that can move the baseline as much as a model can. The
  llama.cpp system names the Ollama one as its `parent:` with a `hypothesis:`, so `pair-test --a` tests the
  change against its parent.
- **Arms on the DGX's incumbent** (added 2026-12-08, after the first DGX run differed from the X3's; see
  [RFC-0014](RFC-0014-chat-baseline-tuning.md)). Each changes one thing from what serves the route today:
  - vLLM with a 16-bit KV cache. The compose has no `--kv-cache-dtype`: the fp8 comes from the checkpoint's
    quantisation config, so "auto" may change nothing. The boot log's KV-dtype line is the evidence;
  - the Q4_K_M file on the DGX's Ollama (run B), which separates the hardware from the runtime and the
    checkpoint. It changes three things at once, so it does not by itself say which one moved a result;
  - an official checkpoint of the same model, if memory allows.
- **Reasoning mode:** Qwen4, Gemma 4 and gpt-oss have one; today's 2507 instruct model does not. Each arm
  states it (off, or low) in its settings.
- **Pilot:** 5 items per goal, 1 repeat, `--use selection`, to trim the models already on the X3 before full
  runs, without spending the test's looks.

All arms are called through LiteLLM on their own `chatbake-*` aliases, so every call is in Langfuse:

- the local aliases point at exactly one backend each, never the live chat route;
- the hosted aliases carry a capped key (proposed: $30 for the whole bake-off).

*Note 2026-12-08: the X3's GPU failed on 2026-12-07, so the X3 runs nothing now. What follows records the
2026-12-04 plan; candidates now run on the DGX in prod mode, one at a time.*

The X3 runs one candidate at a time beside the live chat route (operator, 2026-12-04):

- **Making room:** about 3 GiB of the GTT is free today. A candidate run stops one of the two X3 chat
  copies, which frees about 23 GiB, and restarts it after.
- **Chat during a run:** LiteLLM passes the operator's chat on to the next backend in the route: the other
  X3 copy, then the DGX, then the cloud alias (Qwen3.8-Flash on the Alibaba token plan). A stopped backend
  fails over in 0.2–0.4 s (measured 2026-12-04); a hung one costs the 30 s timeout on each call, so the unit
  is stopped, never paused.
- **Quality runs may share the GPU** with the live copy: the answer does not depend on the load.
- **Speed is measured in a quiet window:** a short run of the 4k-prompt items with both X3 chat copies
  stopped, the operator's chat on the DGX or the cloud for those minutes.

### 6. The decision rule: per goal, then across goals

**Note 2026-12-08: the baseline is redefined.** The X3 arm cannot be re-run, and it behaves differently from
what serves the route now. The baseline is **what serves the chat route today (the DGX's prod-vllm), locked
after a server-settings ladder** (RFC-0014's method, applied to the KV dtype, the checkpoint and the runtime).
The X3 numbers (v4) stay as a historical reference and are not comparable: wherever this section says "the
baseline" it means the DGX one, and the guard numbers below are the X3's.

**Within each goal** (one file per use case, written before any run):

- **Quality:** no worse than what runs now: `quality: {reference: baseline, margin: <set from the baseline>}`
  on the goal's own measure, with `min_items`. "Cannot be separated from the best" is not the rule: on 20
  items every arm would be inseparable (the detectable gap is about 0.4), and the smallest model would win by
  construction.
- **Guards** (`success_criteria.axes`, the same in every goal; an arm outside them is out). *The numbers
  below were the X3's and are to be re-derived from the DGX's prod-mode budget (2026-12-08); no new number is
  set here.*
  - memory held ≤ 38 GB: today's setup (about 35 GB) plus a little. The band's 32 GB is a target, not a wall
    (operator, 2026-12-04: "we are fluid");
  - time to first token ≤ 3 s median on a 4k-token prompt, quiet window (a project axis; the built-in
    `speed` is total latency);
  - generation ≥ 20 tokens/s;
  - not worse than the baseline's mean on the goal's measure (`limit: baseline`, `compare: mean`); a paired
    test on 20 items would never fire.
- **Within the goal:** among the arms that pass, the least memory held (`tie_break: [memory_gb]`).
- **Failed items:** a transport error fails the item and is re-run; a "no such result" answer is scored.

**Across goals** (the model for the chat route):

- an arm qualifies when no primary goal (U1, U2, C1–C5) puts it out;
- among those, the least memory held; then fewer moving parts: one model over a team;
- a table, one row per arm and one column per goal (its score, its guards, in or out), made by the
  project's `cross_goal.py` from `evh goal-leaderboard <goal> --json`.

eval-harness has no view across goals today. Its nearest feature is a guard on another dataset (an axis
with `dataset:`, RFC-042 B4), which ties one goal to another's results; the table keeps the goals
independent instead. A cross-goal view is reported to eval-harness as feedback.

Today's arm is a team: Qwen3-30B (about 25 GB) plus gemma4:12b (about 10 GB), about 35 GB, over the 32 GB
target. The guard is set around it, and the choice still prefers the least memory.

The operator takes the proposed numbers (2026-12-04). The quiet-window baseline checks them: today's time to
first token, 2.2 s on a 3.3k prompt, passes 3 s only narrowly. If the baseline itself fails a guard, the
number is reset from the baseline, and the change is recorded here.

### 7. Stages

The order is the operator's (2026-12-04): this RFC is finished and reviewed by the advisor first; then the
baseline, on eval-harness; then, once the baseline is trusted, how the candidates run is settled.

1. **Build the project:**
   - the repo;
   - the adapter (streaming, tool replay, timing);
   - the recorder;
   - the seven goals on public datasets, in the order of the project's design (conversation first);
   - the judges, validated against public human labels.
2. **Baseline** (`round-open --baseline`): *as written 2026-12-04:* today's Qwen3-30B on Ollama with gemma4:12b
   as the image reader (*2026-12-08: the baseline is now the DGX's prod-vllm after a server-settings ladder; see
   §6 and §9*), in the configuration [RFC-0014](RFC-0014-chat-baseline-tuning.md) locks (system prompt, output length,
   repetition penalty), 3 times; the hosted references once. It is trusted, and stage 3 starts, when:
   1. the dataset and recordings are frozen and committed (`items_sha256`), and every item is passed by at
      least one hosted reference (an item nobody passes is a bad item or a bad recording);
   2. the leaderboard separates the references from the baseline (if not, the items do not discriminate and
      grow first), and `rank-stability` has been read;
   3. the judges' `judge-validate` runs are committed, and `judge-score` runs without `--unvalidated`;
   4. speed is recorded in the quiet window and under load, and memory by the one instrument, with the
      page-cache line (2026-12-08: the instrument and the quiet window are re-derived for the DGX);
   5. the goal file is committed with the operator's numbers, `evh validate` is clean, and the baseline is
      promoted (`limit: baseline` needs it). A run with a null deployment fingerprint is not promoted (§4);
   6. three items run through Open WebUI match the adapter's answers (in November the UI moved a score from
      39/39 to 32/39).
3. **Candidates:** how they run is settled after the baseline (operator). The pilot trims the list, then full
   runs, 3 times each.
4. **Finalists:**
   - the top arms, on the runtime that serves them (the incumbent already ran on both: §5);
   - the team against the single multimodal model;
   - the finalist's hosted copy;
   - goals grown where the decision is close.
5. **Decide and change:** the chosen model goes behind the chat route (the Ollama unit, the llama-server unit,
   the aliases). The decision and its numbers go in an ADR.
6. **Monitor:** the loop in §8 starts on the model that went live.

### 8. After the decision: from bake-off to monitoring

The operator's aim for eval-harness is the whole loop (2026-12-04): a bake-off picks a model, the model goes
to production, and production is evaluated continuously, feeding the next bake-off. This section is the
outline; it is worked out in detail after stage 5.

1. **Capture:** a scheduled job on the mini runs `evh capture --importer langfuse --since-capture`, sampled
   (`--sample-rate`), over the Chat's traces since the last capture. A scrubber (`capture-scrub`) removes what
   must not sit in the repo.
2. **Score what production did:** the same validated judges and rule checks score the captured answers
   (RUNBOOK §15b). Production's answers are scored as they were, without re-running a model.
3. **Watch:** the scores per use case go to VictoriaMetrics, with a Grafana panel and an alert when one drops
   below the bake-off's baseline by more than the margin.
4. **Grow the dataset:** answers that scored badly become candidate items. The operator picks which to keep,
   and they go into the next version of their use case's dataset. Each new candidate meets a harder dataset.

What eval-harness does not do today (its PRD-014 and ADR-0019 Non-Goals): a schedule, a server, and drift
detection between captures. "The commands are what a schedule would call." So the schedule is a launchd job
here, and the comparison between captures is this project's code. Each gap is a candidate for the harness's
own roadmap, reported as eval-harness feedback rather than built around it.

### 9. Rules learned on 2026-12-08

From the first DGX baseline runs and the advisor's review of them (applies to
[RFC-0015](RFC-0015-vision-model-bakeoff.md) too):

1. Server settings are part of the arm. A run with a null deployment fingerprint cannot be promoted to
   baseline.
2. A settings ladder on the incumbent, on the box it will run on, comes before any model comparison.
3. Every warning in the server's boot log is recorded in the arm's notes; one about accuracy is a ladder step.
4. Prove the wire before trusting a baseline: diff the rendered prompt, and for images the bytes that reach the
   server through the UI path.
5. Gaps are reported as paired per-item differences with intervals, not run means plus or minus a spread.
6. A host move re-baselines, and so does a change of checkpoint on the same server; the old numbers are labelled
   historical.
7. A deployment fingerprint taken from a record is a claim: probe what the server actually serves (vLLM's
   `/v1/models` `root`) at the start and end of every baseline run, and keep the probe next to the runs. A test
   that swaps a checkpoint under the same served name is invisible to the served name.
8. The `invented` guard is a rate among attempted answers (invented / (1 − not attempted)), not an absolute
   share. A build that abstains more scores a low absolute `invented` without being right more: on SimpleQA the
   wrong share among attempted answers was NVFP4 0.94, AWQ 0.88, Qwen FP8 0.87 and the X3 0.86 (the advisor's
   third review, 2026-12-08), so an absolute guard set from NVFP4 would fail every build that answers.

## Open questions

Decided by the operator, 2026-12-04:

- **Guard numbers:** as proposed (38 GB, 3 s, 20 tok/s), checked by the baseline. The 32 GB band is a target.
  *(2026-12-08: X3 numbers; to be re-derived from the DGX's prod-mode budget.)*
- **Judges:** Claude and Gemini; validated on public human labels in phase 1, the operator's 30 ratings in phase 2.
- **Items from real use:** Chat traces from Langfuse become items in phase 2, in the private repo.
- **Phase 1 is public data only; every dataset found is integrated** (deciding or as context).
- **The hosted cap:** $30.
- **The project repo:** `chipi/chat-bakeoff`, separate and private, like chipi/harness-bakeoff.
- **Page cache:** counts as memory held.

Still open:

1. **Secondary use cases:** score U3–U6 in a later round, or leave them to their own checks?
2. **The quality margin:** how much worse than today's model a goal's measure may be. Proposed: set
   from the baseline's own spread and the references' gap, before the candidates run.

## Alternatives considered

- **A public benchmark** (MMLU, Arena, BFCL): says how a model does on other people's tasks, not with
  these tools, these questions and this memory. Useful only to pick candidates, which stage 5 does.
- **Live tools instead of recordings:** what the operator sees, but the world moves between arms, and the
  November runs showed one run is not a result even on a fixed world. Rejected for the comparison. A live smoke
  stays useful for regressions after the decision.
- **One judge score for everything:** cheap, and the November judge gave 1.0 to a wrong claim. Facts are
  checked by rule wherever a truth exists; the judge only where none does.
- **Running the bake-off through Open WebUI:** the closest to real use, but the UI's own handling (search
  mode, filters, tool calling) would be mixed into every score. The adapter calls the model the way Open
  WebUI's settings do, the same prompts and the same tool format; a final smoke in Open WebUI confirms it.
- **The harness-bakeoff project:** it scores coding agents; its adapter drives Claude Code, not chat. Its
  layout is reused, not its code.

## Discussion

- 2026-12-04 — Drafted by the homelab session after stages 1–2 with the operator.
- 2026-12-04 — The operator: one goal per use case, compared across goals afterwards, instead of one pooled
  dataset; the weights question goes away.
- 2026-12-04 — Reviewed by the advisor (Fable 5.1) against eval-harness `main` at c04ec80. Taken in: one
  pooled dataset and a non-inferiority goal against the baseline instead of "cannot separate from the best";
  speed in a quiet window; one memory instrument with a page-cache line; replay matching per tool;
  `judge-validate` with two named judges; the baseline's exit criteria; hosted copies and references cut
  to the finalist and three.
- 2026-12-08 — Reviewed by the advisor (Fable 5.1) after the first DGX baseline runs; taken in: a server-settings
  checklist and the rule that a null deployment fingerprint cannot be promoted, the baseline redefined as what
  serves the route today (the DGX's prod-vllm) locked after a settings ladder, with the X3's v4 kept as a
  historical reference, the guards marked for re-derivation from the DGX's budget, arms for a 16-bit KV cache, the
  Q4_K_M file on the DGX's Ollama and an official checkpoint, the incumbent on both runtimes before any
  candidate, and six rules (§9). The X3's GPU failure (2026-12-07) is noted where the X3 runs things.
- 2026-12-10 — Reviewed by the advisor (Fable 5.1) for decisions taken but not recorded; the operator: "fix it all".
  Recorded here, the 2026-12-04 text above kept as it was:
  - **Status:** Accepted, not Proposed. The operator decided on 2026-12-04 and 2026-12-08, and 60+ runs ran under it.
  - **Datasets (v2, 2026-12-04):** MultiChallenge 75, SimpleQA Verified 100, CoCoNot 60 (should not answer) and 30
    contrast (should answer), WildBench v2-hard 30. None of their items is in v1, the small sets prompt P2 was tuned
    on (chat-bakeoff `data/goals/conversation.yaml`).
  - **CoCoNot replaced AbstentionBench** (§3 still names AbstentionBench): CoCoNot's should-refuse and contrast halves
    were available as public Hub configs (chat-bakeoff `docs/harness-feedback.md` #6).
  - **Temperature:** every arm runs at 0.7, the route's own setting, not 0. §3's "at temperature 0 repeats are near
    copies" does not apply; repeats measure real spread.
  - **Graders** live in the adapter's `score()` and are not validated against human labels, so stage 2's
    `judge-validate` criterion cannot be met as built (feedback #2, #16). Open.
  - **Stopped runs were deleted** (chat-bakeoff 5bbaee2), against the project's "frozen" rule (feedback #13). From
    here a stopped run is kept and marked, not deleted.
  - **§9 rule 8 is now built:** `invented_attempted` is the goal's guard (SimpleQA wrong among attempted answers;
    CoCoNot as `invented`), and absolute `invented` is descriptive. Runs scored before it get the figure from their
    stored verdicts (`scripts/invented_attempted.py`, no grader called): NVFP4 v5 0.93, AWQ 0.87-0.89, Qwen FP8
    0.85-0.88, AWQ with an fp8 KV cache 0.82-0.88.
  - **The baseline waits for prod's checkpoint** (RFC-0014, 2026-12-10): v5 is "locked" in text only (no
    `run-promote`), and stage 2's criteria 1, 2, 4, 5 and 6 are unmet. Nothing more runs on v5.
  - **Cheapest path, to decide when the checkpoint is settled:** the hosted references once on conversation, the
    margin from their gap; the Ollama-runtime arm dropped for this phase (a candidate that needs llama.cpp carries the
    runtime in its arm); a 5-item pilot of Qwen4-35B-A3B and Gemma 4 26B-A4B; further goals built in order of
    cheapest scoring, tool-replay goals for the finalists only. To be accepted by the operator as an amendment.
