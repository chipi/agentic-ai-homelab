# The X3 chat model: what runs, who uses it

> **2026-12-19:** the X3's GPU failed on 2026-12-07 and the X3 serves no models; its Ollama is stopped and disabled. `assistant` and `second-brain` now go to vLLM on the DGX (:8003), then the cloud (`assistant-cloud`, Qwen3.8-Flash), per [`infra/litellm/config.yaml`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/litellm/config.yaml). "The model", "How it is reached", "One route", "The runtime as an axis" and "Stages" below are historical, as of 2026-12-04. The use cases, goals and bake-off design still stand ([RFC-0013](../rfc/RFC-0013-chat-model-bakeoff.md)).

**As of 2026-12-04**, read from the live X3 and this repo. This is the starting point for the chat
bake-off (stages below). The design is [RFC-0008](../rfc/RFC-0008-x3-local-assistant.md); what to
evaluate was first listed on 2026-11-04 as goals G1-G8 (below).

## The model (historical, as of 2026-12-04)

| | |
|---|---|
| Model | `qwen3:30b-a3b-instruct-2507-q4_K_M` (Qwen3-30B-A3B Instruct 2507, MoE, 3B active, 4-bit) |
| Server | Ollama 0.40.13, user unit [`infra/x3/ollama.service`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/ollama.service) (stopped and disabled since 2026-12-07), `100.92.54.65:11435` (tailnet only) |
| Settings | context 65536 (Home Assistant asks for the same, or Ollama reloads), `KEEP_ALIVE=-1`, one model loaded, preloaded at start |
| Footprint | 25 GB of the X3's 124 GB unified memory (Strix Halo, Radeon 8060S), measured 2026-12-04 with `/api/ps` |
| Speed (RFC-0008) | 3.3k-token prompt: 2.2 s to first token, 61 tok/s; 16.4k-token prompt: 15.9 s, 47 tok/s |
| Why this one | "a start, not an eval result" (RFC-0008): always-on, small, tool calling. No eval chose it |

Fourteen other models are already pulled on the X3 and are candidates without a download: qwen3.5:122b,
qwen3.8:27b, gpt-oss 20b and 120b, gemma4 12b and 31b, nemotron-3.5 bolt, lightning and super,
mistral-medium-3.5, llama4:scout, phi4:14b, ministral-3:14b and llama3.1:8b. Only one runs at a time.
Testing a model over ~35 GB is the operator's call ([`infra/x3/AGENTS.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/AGENTS.md)).

## How it is reached (historical, as of 2026-12-04)

LiteLLM on the mini ([`infra/litellm/config.yaml`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/litellm/config.yaml)) had three
aliases on the same X3 copy (to 2026-12-07). All went to Ollama's OpenAI-compatible `/v1` except the bake-off alias. Today:

| Alias | Timeout | Fallback | Used by |
|---|---|---|---|
| `assistant` | 30 s, no retries; vLLM on the DGX (:8003) | `assistant-cloud` (Qwen3.8-Flash on the Alibaba token plan) | Hub briefing, Grafana LLM app, Langfuse judge, the chat UIs |
| `second-brain` | 120 s, no retries; vLLM on the DGX (:8003) | `assistant-cloud` (operator, 2026-12-04, replacing 2026-11-26's none) | n8n second brain agent |
| ~~`bakeoff-x3-qwen3-30b`~~ | removed 2026-12-19 (operator): it pointed at the X3's stopped Ollama | none | coding-harness bake-off (Anthropic-style endpoint) |

Home Assistant talks to Ollama directly (its Ollama integration), so its calls skip LiteLLM: no
failover, no Langfuse trace.

## Use cases today

| # | Use case | Caller | Shape of the work |
|---|---|---|---|
| U1 | **Second brain in Slack** | n8n Tools Agent ([`gen_sb_agent.js`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/n8n/flows/gen_sb_agent.js)), via sb-bridge | Question → up to 8 tool steps over three MCP tools (library, docs, tasks) → an answer with citations, which a code node checks against the tool results. Temperature 0 |
| U2 | **Ops chat** | LibreChat and Open WebUI side by side ([`infra/x3/assistant-ui-eval`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/x3/assistant-ui-eval)) | Operator questions answered from tools: hub status and timeline, Grafana MCP, GlitchTip, fleet queue, site analytics |
| U3 | **Morning briefing** | Hub [`briefing-job.js`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/homelab-home/src/briefing-job.js) | Write an opening from given facts; no tools. Langfuse trace `hub-briefing` |
| U4 | **LLM judge** | Langfuse evaluator `briefing-faithfulness` | Score whether a briefing says only what its facts support |
| U5 | **Panel descriptions** | Grafana LLM app | Describe a dashboard panel |
| U6 | **Home Assist** | Home Assistant (on the mini), eval in the home-automation repo (`scripts/assist_eval.py`) | Answer from home entities; device control off |
| — | Coding harness (not a chat use) | `/work/harness-bakeoff` on the X3 | Claude Code headless on the model; smoke only, on hold since 2026-11-21 |

## What we already know about it

From the UI eval results (2026-11-04):

- **Tool use is its weakest link:** invented arguments, retry loops (15 identical failing calls in 3.5
  min), answering "no errors" after a failed call.
- **It cannot pick events out of a large blob:** times changed, invented deploys (1/3). When code did
  the selection and served short lists, it scored 11/12.
- **Grounded answers pass when code computes the facts:** H4/H5 39/39 in LibreChat, 32/39 in Open WebUI
  over three runs. The UI changes the score with the same model and prompt.
- **One run is not a result:** the same UI scored 8/13 and then 3/13 on consecutive runs.
- **The Langfuse judge is inconsistent:** it caught two wrong claims (0.78), then gave 1.0 to the same kind of error.

## What to evaluate: goals G1-G8 (2026-11-04)

Written at the end of RFC-0008's step 1, as the list for a later session with eval-harness. G1-G6 measure
the work; G7 and G8 rerun the same datasets with different arms. The bake-off ([RFC-0013](../rfc/RFC-0013-chat-model-bakeoff.md))
is where G7 and G8 are done.

| # | Goal | Question it answers | Items and labels |
|---|---|---|---|
| G1 | **Grounded answers** in the chat | Does the assistant answer with the right facts? | The chat eval sets below; expected facts derived by rule from a `status.json` snapshot taken before and after the question |
| G2 | **Tool use** | Does it pick the right tool and call it with valid arguments, without loops? | The G1 questions scored on the calls; Langfuse's recorded `tool_calls` are a ready production dataset; the tools' OpenAPI specs define a valid argument |
| G3 | **Briefing faithfulness** | Does the morning briefing's opening say only what its facts support? | Briefings (traces tagged `hub-briefing` in Langfuse since 2026-11-04; `www/briefing/*.json` on the mini since 2026-11-03); labels per claim (supported, unsupported, contradicted), human-labelled for a first ~30 |
| G4 | **Panel descriptions** (Grafana LLM app) | Are generated descriptions correct and useful? | The 316 panels of the 20 dashboards; the 185 with a human description are the reference, the 131 without are the production set; rubric: right metric, unit and reading, nothing invented |
| G5 | **Judge reliability** | Can we trust the Langfuse judge (G3) and any other judge? | The judge's per-claim verdicts against human labels (precision and recall for "unsupported") and its consistency over repeats; the harness refuses judges not validated against people |
| G6 | **Home answers** (Home Assistant) | Does Assist answer from the right entity, with no action attempted? | Owned by the home-automation repo (`scripts/assist_eval.py`): 8 questions scored against entity states read at the same moment, switch states diffed to prove no action; first results 6-7/8, 0 actions in 40 questions |
| G7 | **System comparisons** | Which UI, prompt, context size and serving path give the best results, at what latency and cost? | Arms over G1-G3: LibreChat against Open WebUI, prompt versions, 32k against 64k, local against failover, hung or stopped X3, tool design (model filters the list against code computes the answer), cost and latency per answer |
| G8 | **Model comparison** | Which model should run always-on, and which should be the failover? | The same frozen datasets against other models: the X3's other Ollama models, the DGX's production Qwen (FP4), hosted models through LiteLLM (a frontier model as the silver reference) |

What the November runs taught about scoring: H7 events are scored by local time against `timeline.json`;
analytics numbers count only on the answer line naming their site. When code did the selection and served one
short list per call, H7 went from 1/3 to 11/12 and H6 from 4/8 to 7/8.

Open questions for the evaluation session (2026-11-04): how to record tool responses once and replay them to
every arm (frozen snapshots against live); whether the chat UIs enter an `adapter.py` through the browser (what
the operator sees, slow) or through the gateway (fast, but skips the UI that G7 shows matters); who labels the
gold sets and how many items stop a ranking from moving (`evh rank-stability`); whether G6 runs in the harness
or stays in home-automation. Not measured anywhere: paraphrase robustness, voice and the phone, cost per answer,
aggregated failover counts, and why LibreChat and Open WebUI differ.

## Evaluation assets that exist

- **Chat eval sets** ([`infra/x3/assistant-ui-eval/evalsets`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/x3/assistant-ui-eval/evalsets)):
  - files `h4-h5` (13), `errors`, `h6` (2), `h7` (3) and `analytics` (3);
  - expected facts are derived by rule from a live `status.json` snapshot, not hand-labelled
    (`run-evalset.mjs`);
  - they run live, so the truth moves. A model comparison needs frozen tool responses.
- **Second brain proof:** [`sb-agent-proof`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/n8n/flows/sb-agent-proof).
- **Home Assist eval:** in the home-automation repo.
- **eval-harness:** [chipi/eval-harness](https://github.com/chipi/eval-harness), checkout `/work/eval-harness/main`.
  - The bake-off uses `main` (0.9, work in progress; operator, 2026-12-04), pinned to the commit of each
    run. v0.9.0 is released (2027-01-01, tag on f379587f); the earlier 0.9 builds cannot read records with `content` or
    `readers`, so a project moves its pin and its data in one commit (the harness's UPGRADING, "From 0.8.3 to 0.9.0").
  - The plug-in flow is `dataset-create` → a `systems/<id>.yaml` with an `adapter.py`
    (`call_system`, `score`) → `evh run --repeat N` → `run-compare`, plus a round per goal.
  - 0.9 adds `chart progression`, guards on another dataset, and `served:` models in a run record.
- **The earlier coding bake-offs:**
  - [`provider-bakeoff/`](https://github.com/chipi/agentic-ai-homelab/tree/main/provider-bakeoff):
    10 providers, 2 tasks, exact-match and judge scoring;
  - harness-bakeoff: eval-harness 0.8.0, Langfuse project `harness-bakeoff`.

## Observability

- **Langfuse:** every call through LiteLLM (project `agents`; keys `assistant-ui-eval`, `hub-briefing`,
  `grafana-llm`, `langfuse-judge`).
- **Loki:** the Ollama log, `job="ollama"` (loads, offload, per-request tok/s).
- **Alerts:**
  - the mini's blackbox probe of `/api/ps` requires the model to be loaded (alert `x3-ollama-down`);
  - an alert on the X3's GPU memory.
- **Hub:** shows local against failover spend.

## Gaps found

- **G8 never ran:** "is `qwen3:30b-a3b-instruct-2507` the right always-on model" is open. No dataset exists
  in the harness yet (NEXT_STEPS: "the evaluation session with eval-harness").
- **No eval set** for U1 (second brain), U3 (briefing), U4 (judge) or U5 (panel descriptions).
- **Home Assistant** pins the model tag itself, so a model change touches three places: the Ollama unit,
  the LiteLLM aliases and HA's integration (also n8n's default in `gen_sb_agent.js`).

## Use cases the bake-off scores (operator, 2026-12-04)

The aim: a local model that replaces the operator's daily ChatGPT use, and still does the homelab jobs
above.

| Tier | Case | What it needs from the model |
|---|---|---|
| Primary | **U1 second brain** | Tool calls over library, docs and tasks; answers that cite only what the tools returned |
| Primary | **U2 ops chat** | Picking the right tool with valid arguments, no loops; facts copied exactly |
| Primary | **C1 conversation** | Everyday questions and follow-ups over several turns; knowing when it does not know |
| Primary | **C2 writing** | Drafting and rewriting (messages, docs, emails) to a brief, in the asked tone and length |
| Primary | **C3 summarising a document** | An everyday document (an article, a report, a long email thread) summarised or questioned, faithfully, no invented content |
| Primary | **C4 web browsing** | Searching the web, reading pages, and answering with sources |
| Primary | **C5 images** | Reading a screenshot, photo, chart or scanned page, and answering about it |
| Primary | **U7 Slack as a chat window** | The assistant is a member of a channel (and DMs); the operator chats with it there and asks it to act (which actions: open, see below) |
| Primary | **U8 note taker in Slack** | Added to a conversation (a channel or a thread), it keeps notes: a summary, decisions, action items with owners, faithful to who said what |
| Secondary | U3 briefing, U4 judge, U5 panel descriptions, U6 Home Assist | As in the table above |

U7 and U8 (operator, 2026-12-04) grow from what exists:

- The second brain's Slack app answers an `@mention` through `sb-bridge` (Socket Mode, `app_mention`
  only) and the n8n agent ([n8n README](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/n8n/README.md)).
- U7 adds plain messages in its channel and DMs (no mention needed) and actions.
- U8 adds reading a whole conversation (`channels:history`, `groups:history`) and writing notes back.
- U8 sends other people's messages to the model. With a cloud last-resort fallback, they can reach the
  cloud when both local backends are down.
- **For the bake-off** (operator, 2026-12-04; building U7 and U8 comes later):
  - U7's actions: create a task, add to the second brain library, check the homelab's status, draft a
    message, with the tooling that exists.
  - U8 runs only when asked. Action items go to Google Tasks (or Google notes), the easiest path from
    the n8n Google flows, with no new authentication now. Other people's messages stay local only.
  - In the bake-off the tools are recorded and replayed, so no Slack or Google access is needed to
    score them.

**The principle: the most value from the least memory** (operator, 2026-12-04). This is a chat model,
not a coding one: large context is not a goal.

- The bake-off ranks arms by quality for the memory they hold while loaded (`/api/ps`, the model plus
  its KV cache at the chosen context), not by quality alone.
- A smaller model that comes close wins over a bigger one that is a little better.
- **The band is 8–32 GB held** (operator, 2026-12-04). This is not a hard cap: it is what a machine with
  64 GB in total can give these use cases.
  - Local candidates are chosen inside the band. The X3's big models (qwen3.5:122b, gpt-oss:120b,
    nemotron-3.5-super, mistral-medium-3.5 and llama4:scout) stay out.
  - The hosted references stand in for "what more memory would buy".
- Context is sized to the use cases, not to the model's maximum.
  - Each arm runs at the smallest context the U1/U2 tool lists and the C3 documents fit in.
  - Today 64k is set for Home Assistant, not for need. The 32k overflow on 2026-11-04 came from 22 tools
    in one prompt.

What the new cases change:

- **Images rule the current model out of C5:** `qwen3:30b-a3b-instruct-2507` has no vision (Ollama
  capabilities: completion, tools, thinking).
  - Local models with vision: qwen3.8:27b, qwen3.5:122b, gemma4 12b and 31b, mistral-medium-3.5,
    nemotron-3.5 bolt and super, llama4:scout and ministral-3:14b.
  - The bake-off compares two shapes for C5 (operator, 2026-12-04):
    - **one multimodal model** for everything;
    - **a team:** a text model plus a small vision model it hands images to, whose memory counts
      together against the 8–32 GB band.
  - **The team is wired as a tool** (operator, 2026-12-04). The vision model is only a tool the text
    model calls (`describe_image`: an image and a question in, text out). The operator never talks to it
    directly, and the text model writes every answer.
- **Web browsing's search backend is SearXNG**, self-hosted and free (operator, 2026-12-04).
  - It has been live since 2026-12-04 ([`infra/searxng`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/searxng)),
    on the mini until 2026-12-23 and on `svc-1` since (ADR-0016 wave 1). It holds about 96 MiB.
  - Open WebUI on the X3 uses it, through `https://searxng.tail6d0ed4.ts.net` (the mini's reverse proxy).
  - Its **Chat** model is the everyday model: a general prompt, and web search on by default and run
    before every answer.
  - It is reachable from the operator's devices at `https://omarchy.tail6d0ed4.ts.net:8444`.
  - Also live in Chat (2026-12-04, each tested end to end through Open WebUI's API):
    - **Images:** the image reader filter sends each image to LiteLLM's `vision` alias, gemma4:12b on the
      X3 (until 2026-12-07; since then on the DGX in prod mode, `infra/vllm/vision`, :8006, with `vision-cloud` in the other modes, after the X3's GPU failed; [`llama-vision.service`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/llama-vision.service)).
      The text model answers from the reading; an invoice and a ticket were read right, about 16 s each.
    - **The second brain's tools:** library, docs and tasks, the Slack agent's own servers, through
      `second-brain.tail6d0ed4.ts.net`.
      - The library answered with real titles.
      - Docs and tasks fail inside n8n until its Google credential is reconnected.
    - **Memory:** facts carried across chats, with the background review on.
    - **Voice:** speech-to-text on Open WebUI's local faster-whisper base. A 22 s clip transcribed in 4.2 s on
      CPU; the container holds 0.9 of its 2 GB. Speech out is the browser's. LibreChat at
    `:8443` has no web search yet: its search needs a page scraper (Firecrawl) and a reranker, which are
    new dependencies.
  - Open WebUI and LibreChat each have a web search feature that takes such a backend.
  - For the bake-off, frozen search results and pages keep the arms comparable.
- **C1–C3 have no truth from a snapshot:** they need a judge or a rubric, and the judge must first be
  checked against the operator's own ratings on a sample (G5 above).

## Local and hosted arms (operator, 2026-12-04)

The goal is to run locally, but each local arm is compared with hosted models. Choosing a model is one
question; how that model does on the X3 against its hosted copy is another.

- **Same model, local against hosted:** the gap that 4-bit Ollama on the X3 costs.
  - Today's pair is `assistant` against Qwen3-30B-A3B hosted on its own `chatbake-*` alias (`assistant-cloud` is Qwen3.8-Flash since 2026-12-04, so it is no longer the same model); each local
    candidate gets its hosted copy where one exists.
  - These pairs also catch a serving problem (template, tool-call parsing) as opposed to a model one.
- **Hosted references:** the chat models of the coding bake-off, through the same LiteLLM.
  - Alibaba (DashScope subscription, `DASHSCOPE_API_KEY_BAKEOFF`): qwen4-max, qwen3.7-plus, qwen3.8-flash.
  - Others: kimi-k3.1-pro, kimi-k2.7-code (and highspeed), glm-5.3, glm-5.2, glm-5.3-flash,
    deepseek-v4-pro and deepseek-flash.
  - They are the ceiling a local arm is measured against, not candidates to run.
- **Not reusable as they are:** the `bakeoff-*` aliases call Anthropic-style endpoints for Claude Code.
  The chat bake-off calls each provider's OpenAI-style chat endpoint, with its own aliases and a cap.
- **Hosted arms are judged on quality and latency only:** memory has no meaning for them. Their cost per
  run is reported.

## One route for every use case (operator, 2026-12-04; historical: the X3 steps left the route 2026-12-07)

Today the route is the DGX, then the cloud.

Every caller goes to LiteLLM on the mini, through one model group with the same rules:

1. Ollama on the X3 (local)
2. vLLM on the DGX (local, production)
3. the cloud: Qwen3.8-Flash on the Alibaba token plan (last resort)

llama-server's copy was step 2 until 2026-12-04: it was stopped to free memory and left the route, and its port
(11436) is now the chat bake-off's candidate slot. One of Ollama and llama-server stays after the bake-off. During a
bake-off candidate window Ollama is stopped (one model on the X3 at a time, operator), and chat runs on the DGX.

- **Live since 2026-12-04** (LiteLLM `ee10801`, the same three backends under `assistant` and
  `second-brain`). Failover measured through the gateway:
  - Ollama stopped: llama-server answered in 0.2–0.4 s.
  - Both X3 backends stopped: the DGX answered in 0.3 s.
  - A hung Ollama still costs its 30 s timeout on every call (see the config's comment).
  - The cloud step was not exercised; it is the fallback already proven in RFC-0008.
- **The DGX step is the same model:** `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` on the DGX's production
  vLLM (:8003, the prod pipeline's extraction slot).
  - The operator runs it and changes GPU modes in the day. It is used whenever it is up, with no time
    window and no limit (operator, 2026-12-04).
  - When it is down, the route skips it.
- **Callers keep their alias names** (`assistant`, `second-brain`) as names for the group, and their own
  keys, so traces and spend still show who called.
- **`second-brain` now falls back to the cloud** as the last step, which replaces the 2026-11-26 "no cloud".
  U8, a different case, stays local only.
- **Home Assistant joins last, as its own item.** Its Ollama integration cannot point at LiteLLM.

## The runtime as an axis (operator, 2026-12-04; historical, no X3 to run it on)

- **Today:** Ollama serves the X3 chat model; vLLM serves the DGX's models.
- **The candidate (operator, 2026-12-04):** llama.cpp 1.0 (`llama-server`), released 2026-11-13 by
  ggml-org, the llama.cpp team that joined Hugging Face in February 2026.
  - Its release notes name an FP8 KV cache and an MoE expert cache. Both bear on memory held, which is
    the bake-off's measure.
  - `llama-server` speaks the OpenAI chat API, with tool calls, so LiteLLM and the harness reach it as
    they reach Ollama.
- **How it enters the bake-off:** the same model and the same GGUF quantization, served by Ollama and by
  `llama-server`. This yields one paired difference per model: the runtime's effect on quality,
  latency and memory.
  - It runs on the finalists only, not on every candidate.
- **Not decided:** installing llama.cpp on the X3 is a new dependency (the operator's go). The X3 runs
  one model server at a time ([`infra/x3/AGENTS.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/AGENTS.md)).
  - A runtime arm therefore needs Ollama's model unloaded while it runs, which stops `assistant` and
    `second-brain` for that time. `assistant` fails over to the cloud; `second-brain` does not.
- **vLLM is out of scope:** the DGX's vLLM is a different box with a different job.

## Stages (operator, 2026-12-04; historical)

1. **Lay out what we have.** This page.
2. **Solidify the use cases:** done above (U1, U2 and C1–C5 primary; U3–U6 secondary). The
   measure is value per GB held. Memory band 8–32 GB, SearXNG for search, and vision as a tool are decided.
3. **Design the chat bake-off** on eval-harness 0.9, proposed in [RFC-0013](../rfc/RFC-0013-chat-model-bakeoff.md):
   - one dataset per use case, with frozen tool responses for the tool-using ones;
   - the scoring per item, the repeats, and the latency and memory limits as guards.
4. **Run the current model through it:** the baseline.
5. **List the candidates:** done in [RFC-0013 §5](../rfc/RFC-0013-chat-model-bakeoff.md#5-arms): Qwen4-35B-A3B, Gemma 4 26B-A4B and E4B, and the models already on the X3. Amazon has no open chat model in the band.
6. **Compare them** against the baseline, then decide.
