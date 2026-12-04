# RFC-0013 — The chat model bake-off: how we evaluate chat models

**Status:** Proposed (drafted 2026-12-04 for the operator's review).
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
- **The measure is value per GB held.** The band is 8–32 GB, for a 64 GB machine. A smaller model that comes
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
- **Tooling:** eval-harness `main` (0.9, work in progress), pinned to the commit of each run.

## Proposal

### 1. One project, outside this repo

The bake-off is an eval-harness project of its own, `chipi/chat-bakeoff` (private), laid out like
chipi/harness-bakeoff:

- an adapter;
- `data/` (datasets, systems, goals, labels, runs);
- fixtures.

eval-harness records the git commit of every run, and the runs and recorded tool answers would flood this
repo's history. This repo keeps the design (this RFC) and the results summary (a page under `docs/reference/`).

### 2. Datasets: one per use case, recorded inputs

Every arm must see the same world, or a difference between arms is the world moving. So each tool-using item
carries its tool answers, recorded once, and the adapter replays them.

| Dataset | Items (first cut) | Source | Tools replayed |
|---|---|---|---|
| `u1-second-brain` | 20 | questions in the operator's words about their library, Drive notes and tasks | library `search`/`read`, docs `search`/`read`, tasks `list` |
| `u2-ops` | 20 | the November evalsets (h4-h5, h6, h7, errors, analytics), frozen from one snapshot | hub status, timeline, GlitchTip |
| `c1-conversation` | 20 | multi-turn everyday questions, including some it should not know | none |
| `c2-writing` | 20 | briefs: a message, an email, a rewrite to a tone and length | none |
| `c3-summarise` | 15 | real documents of 2–12k tokens, with questions about them | none |
| `c4-web` | 20 | questions needing fresh facts | SearXNG results and the fetched pages, recorded |
| `c5-images` | 20 | screenshots, receipts, photos of text, charts, plain photos | none (the image is the input) |

- **Recording tool answers:**
  - A recorder runs each U1/U2/C4 item once against the live tools and stores every call with its answer.
  - In a run, the adapter answers a call from the recording when the name and arguments match.
  - A call with no match gets "no such result". It is counted as a tool error, so invented arguments cost
    the arm.
- **Items from real use:** C1–C3 items may come from the operator's own Chat traces in Langfuse (eval-harness
  tutorial 6, datasets from production), with the operator's pick of which to keep.
- **Size:** 15–20 items each is enough to see large differences and to learn. A paired test on 20 items
  separates only clear gaps; datasets grow where the decision is close.

### 3. Scoring

| Kind | Datasets | How |
|---|---|---|
| Facts | U1, U2, C4, C5 | each item has its expected facts, derived by rule from the recording (as `run-evalset.mjs` does) or written once. Pass when every fact is present and nothing contradicts it. Numbers have a tolerance. |
| Tool use | U1, U2, C4 | from the replay log: right tool, valid arguments, no repeated identical call, no answer after a failed call that claims success |
| Faithfulness | U1, C3, C4 | every claim in the answer is supported by a tool result or the document; a judge checks claim by claim |
| Quality | C1, C2, C3 | a judge with a written rubric per dataset (helpful, correct, follows the brief's length and tone, says when it does not know) |

- **The judge:**
  - A hosted model of a different family than the arms it judges, through LiteLLM on its own capped key.
  - Before its scores count, the operator rates a sample of 30 outputs by the same rubric. The judge is
    kept only if it agrees with them well enough (G5: the November judge was inconsistent).
- **Repeats:** every arm runs 3 times. Its spread on identical input is the noise floor; a difference smaller
  than that is not a difference.

### 4. What is measured besides quality

| Measure | How | Why |
|---|---|---|
| Memory held (GB) | Ollama `/api/ps` `size_vram`; for llama.cpp, the GPU's GTT before and after load; at the context the arm runs with | the ranking's denominator |
| Time to first token | streamed calls, median and 90th percentile per dataset | a chat that answers in 2 s and one in 15 s are different products |
| Tokens per second | generation rate, median | the same |
| Context used | the arm's set context, the smallest that fits the dataset's longest item | sized to need |
| Cost | hosted arms only, per run | references are not free |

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
- **Hosted copies:** each local candidate's own model, hosted, where a provider serves it.
- **Hosted references:** the ceiling. They run once per dataset; they are not candidates.
- **Runtimes:** only the finalists run on both Ollama and llama.cpp.

All arms are called through LiteLLM on their own `chatbake-*` aliases, so every call is in Langfuse:

- the local aliases point at exactly one backend each, never the live chat route;
- the hosted aliases carry a capped key (proposed: $30 for the whole bake-off).

The X3 runs one candidate at a time beside the live chat route. That leaves about 3 GiB free on the GTT
today, so a candidate run stops the vision server and, if needed, llama-server's Qwen copy, and restarts them
after.

### 6. The decision rule (a goal per use-case group)

eval-harness goals make the rule explicit before any run:

- **Measure:** the primary pass rate, the mean over U1, U2 and C1–C5. Each dataset weighs the same.
- **Guards** (an arm outside them is out):
  - memory held ≤ 32 GB;
  - time to first token ≤ 3 s median on a 4k-token prompt;
  - generation ≥ 20 tokens/s;
  - not significantly worse than the baseline on any primary dataset.
- **Choice:** among the arms the tests cannot separate from the best local arm, the one holding the least
  memory. Ties go to fewer moving parts: one model over a team.

The numbers in the guards are proposals; the operator sets them before the first run.

### 7. Stages

1. **Build the project:**
   - the repo;
   - the adapter (streaming, tool replay, timing);
   - the recorder;
   - the seven datasets, with the operator writing or picking the C items;
   - the judge, validated against the operator's 30 ratings.
2. **Baseline:**
   - today's Qwen3-30B on Ollama, and gemma4:12b as the image reader;
   - the hosted references once.
   - This shows the gap and whether the datasets separate anything at all.
3. **Candidates:** the list above, each 3 times.
4. **Finalists:**
   - the top arms on both runtimes;
   - the team against the single multimodal model;
   - datasets grown where the decision is close.
5. **Decide and change:** the chosen model goes behind the chat route (the Ollama unit, the llama-server unit,
   the aliases). The decision and its numbers go in an ADR.

## Open questions

1. **The guard numbers:** 32 GB, 3 s, 20 tok/s. Right, or different?
2. **The judge:** which hosted model, and is the operator willing to rate 30 outputs once to validate it?
3. **Items from real use:** may C1–C3 items come from the operator's Chat traces in Langfuse? They are
   private, and they would sit in a private repo.
4. **The hosted cap:** $30 for the whole bake-off?
5. **The project repo:** `chipi/chat-bakeoff`, separate and private as proposed, or a folder here like
   `provider-bakeoff/`?
6. **Secondary use cases:** score U3–U6 in a later round, or leave them to their own checks?
7. **Weights:** each primary dataset equal, or images and web count less than the second brain and ops?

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
