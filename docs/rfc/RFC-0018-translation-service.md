# RFC-0018 — The translation service

**Status:** Proposed (drafted 2026-12-11 for the operator and the advisor's review; §7's fallback decided by the operator the same day).
**Relates to:** [RFC-0017](RFC-0017-translation-bakeoff-stage2.md) (the bake-off that chooses the engine; this RFC is
the service that engine runs behind, and the same whichever engine wins), [RFC-0016](RFC-0016-translation-engine-bakeoff.md),
and [`docs/wip/translation-service-plan.md`](../wip/translation-service-plan.md) (the 2026-11-04 proposal, which this
RFC supersedes and keeps the decisions of).

## Motivation

Translation is used in three places, and each would otherwise solve the same problems on its own:

- **the podcast pipeline** translates episodes into English, unit by unit, through raw pass-through routes to the
  DGX's `:8005`, so it has to know TranslateGemma's prompt format;
- **Orrery** needs English translated into 13 languages, today by an LLM first pass (Orrery ADR-033);
- **the chat** (Open WebUI, LibreChat) and **Claude Code sessions** should be able to say "translate this" and get
  the whole translation back, without the agent splitting text, stitching it, or knowing any engine's format.

The operator, 2026-12-11: the engine is a universal translation engine, the podcasts its first use case (RFC-0017
D38), and this service is its second use case (D39); the service is a separate problem from choosing the engine, and works the same way whatever
wins. A document is not a list of paragraphs: translated piece by piece it can read like a Frankenstein (RFC-0017 §6),
so the service, not the caller, is where a document is made whole.

## Decisions carried over (operator, 2026-11-04)

1. **Languages:** into English (the podcasts' es, it, pt, de, fr) and English into every language Orrery uses (es,
   fr, de, pt-BR, it, nl, sr-Cyrl, zh-CN, ja, ko, hi, ar, ru).
2. **Where the code lives:** by default a folder in this repo (`translate/`, next to the hub), running on the mini;
   a separate repo only with a reason.
3. **The fallback when the DGX's translation model is down** is worked out here (§7), with its cost.

Settled since: Orrery's translations were made by an LLM first pass (Orrery ADR-033), so they are not references.

## Design

### 1. One service, one operation

A small HTTP service on the mini, next to LiteLLM (always on; neither the DGX nor the X3 is the place for something
prod depends on).

- `translate(document, target, source?, glossary?, format?)`: returns the assembled translation and a report
  (units sent, units failed, glossary terms applied, consistency findings, engine and version, time).
- `detect_language(text)` and `languages()` (per engine; not every engine covers all 13 Orrery locales).
- `format`: `text`, `markdown` or `transcript` (turns with speakers, as the pipeline has them).

### 2. How a document is translated

Code does what models get wrong; the engine only translates units (the lesson of the X3 assistant work: selection
and formatting in code). This is RFC-0017 §7's option D, built in steps:

1. **Segment by structure:** Markdown blocks (headings, paragraphs, list items, tables, code left as is), transcript
   turns, sentences inside a block when one is longer than the engine's limit (4,096 tokens on the DGX models,
   2,048 in). Links, numbers with units, inline code and placeholders are protected and put back.
2. **Glossary:** the caller's glossary (Orrery has one per locale) plus names and terms found in the document, each
   with one translation, decided once per document by an **instruction-following model** (a second alias, the
   service's editor: prod-vllm's Qwen3-30B or a cloud model). MT engines such as TranslateGemma and LMT-60 do not
   reliably follow instructions, so they cannot extract a glossary.
3. **Units with context:** each unit goes with the glossary entries it contains and the previous N source sentences
   as context, marked not to be translated (RFC-0017 §7 option B; the pipeline already has the knob and the rules
   already parse context lines). N is per engine. A sentence-level engine (LMT-60) cannot take context, because it
   merges lines into one paragraph (RFC-0017 D20, D36): for it the document technique is the glossary and the checks.
4. **Assembly and checks:** the units go back into the structure; the checks of RFC-0017 §8.1 run (names and terms
   rendered the same way, numbers and Markdown kept, line counts, the pipeline's rules). Re-sending a unit to a
   deterministic MT engine returns the same text, so **repairs go to the editor alias** with the finding; a unit that
   still fails is marked in the output and the report, never dropped.

Placeholders protecting links and inline code may themselves be mangled by MT engines: tested on Orrery's
encyclopedia set first.

Units are sent in parallel up to the engine's concurrency (4 on the DGX, as the pipeline does).

### 3. The engine is a setting

Each engine has an adapter: its prompt format (TranslateGemma's template, a model card's prompt, a chat prompt), its
unit size (unit or sentence), its limits and its languages. The bake-off's adapters (chipi/translation-bakeoff
`adapter.py`) are the starting point. Calls go **through the gateway** (a key, a budget, Langfuse traces), to an
alias (`translate`), so the bake-off's winner is a change of alias and adapter, and no caller changes.

### 4. Three faces

| Caller | Face |
|---|---|
| Claude Code sessions | an MCP server (streamable HTTP over the tailnet), a typed `translate` tool |
| Open WebUI and LibreChat | OpenAPI for Open WebUI, MCP for LibreChat, applied like the hub's tools |
| The podcast pipeline | plain HTTP, replacing the three raw routes (last, as the podcast session's change) |

In the chat, "translate this" calls the tool with the whole text; the agent splits and stitches nothing.

### 5. Long documents

A 3,000-word essay is about 30-60 units. The service answers within the chat's tool timeout or returns a job id and
the translation when done (to be measured: the first build reports the time per 1,000 words per engine).

### 6. Observability

Every call is traced (Langfuse through the gateway) with the document's id, units, failures and timings; failures and
fallbacks are logged as ops events, like the pipeline's.

### 7. When the engine is down

The DGX's translation model runs only in GPU modes `prod` and `ollama`. Options:

| Option | Cost | Behaviour |
|---|---|---|
| A. Unavailable, said at once | $0 | the service checks the alias first and answers "translation engine down" in under a second, never waits for a timeout |
| B. A paid hosted model as fallback (the bake-off's references are candidates: qwen4-max on the Alibaba plan, flat; DeepL, quota) | per use | always answers; the report names the fallback engine |
| C. A queue: accept the job, translate when the engine is back | $0 | for Orrery's batch work, not the chat |

**Decided (operator, 2026-12-11): B, through LiteLLM, local first and then the cloud, the same pattern as vision and
chat.** LiteLLM is the proxy: the service calls one alias, `translate`, served by the DGX engine, and LiteLLM's
`fallbacks` send the call to `translate-cloud` when the local engine fails or is down, as `vision` falls back to
`vision-cloud` and `assistant` to `assistant-cloud` today (`infra/litellm/config.yaml`, the `fallbacks` line). The
report names the engine that answered (the response's `model`). Which cloud model serves `translate-cloud`, and on
which plan, is to be proposed with its cost: the bake-off's references are the candidates (qwen4-max led CometKiwi
on every language; the vision and chat fallbacks use the Alibaba token plan).

**Per caller (the advisor's review, accepted by the operator 2026-12-11):** the cloud fallback is for the chat and
Orrery. **The podcast pipeline keeps a no-fallback alias** (`translate-podcast`): `infra/litellm/config.yaml` records
for the pipeline's $0 DGX aliases that "NO fallback of any kind may ever be added (a fallback would turn a free local
call into a paid cloud one)", and RFC-0016 §5 keeps publisher transcripts from leaving the infra. Reversing either is
the operator's explicit decision, not a side effect of this service.

**Prerequisite:** LiteLLM's `fallbacks` act on model aliases only, and `translate` today is three raw pass-through
routes (`/v1/translate/v1/completions` and its siblings), which no fallback reaches. A `translate` model alias
(hosted vLLM, the DGX's `:8005`) comes first. Its timeout is set to what the service tolerates: a fallback fires on
an error or a refused connection (a stopped container, a cold load), not on a slow engine.

One technical point to settle when it is built: LiteLLM's fallback re-sends the same request body, so both engines
must accept the same request. Vision works because both sides speak chat completions with an image. TranslateGemma
today is called through raw completions with its own template, which a cloud chat model does not expect. Two ways:
(1) serve the local engine through chat completions with a prompt both sides accept (to be checked: TranslateGemma's
chat template wants structured language codes, not free text); or (2) keep the per-engine adapter in the service
and let LiteLLM fall back between two aliases that each take their own format, the service reading which one answered
and rendering for it. (1) keeps LiteLLM the only router, as the operator wants; (2) is the fallback if (1) costs
quality. A queue (C) stays an option for batch callers that would rather wait than pay.

**Way (1) first, checked before any code (5 minutes):** send a unit as a plain-string chat message to vLLM's
`/tokenize` with `messages` (the gateway already passes `/v1/translate/tokenize` through) and compare the token ids
with `/tokenize` of the pipeline's raw prompt. Identical: (1) costs nothing. Different: run RFC-0017 §1's reproduction
check on 20 units; if quality drifts, serve vLLM with a custom `--chat-template` that renders string content as the
raw prompt does. Way (2) only if both fail.

## How it is evaluated

Through the harness as RFC-0017 §13's goal 3 (`translation_service`): a document in, a document out, scored by
RFC-0017 §8 (consistency and structure checks, window metrics, the validated document judge), plus the time for a
3,000-word document and the behaviour on failure. The service with engine X is one arm; the same service with
engine Y another, so the engine comparison and the service test share one set of documents (Orrery's essays and
encyclopedia, whole podcast episodes).

## Order

1. The advisor reviewed it with RFC-0017's stage 3 (2026-12-11; changes made in §2 and §7).
2. **Not before** the bake-off's engine is swapped into prod and has run there (RFC-0017 D39, operator 2026-12-11).
3. The `/tokenize` check (§7) and the `translate` model alias, before any code.
4. Build the service on the engine prod runs then, with segmentation, units with context and assembly;
   then the glossary and the checks.
5. The MCP and OpenAPI faces, so other agents use it from their harnesses; wire Claude Code and Open WebUI.
6. Evaluate it as goal 3; later engine changes are a swap of alias and adapter.
7. The podcast pipeline moves to it (the podcast session), on its no-fallback alias.

## Non-goals

- Choosing the engine (RFC-0017).
- Translating audio: the service takes text; speech goes through transcription first, as the pipeline does.
- Replacing Orrery's i18n tooling: Orrery may call the service; how it stores translations stays Orrery's.

## Not covered

- Whether one glossary-and-context design suits both directions (into English, out of English) equally; measured
  per direction by RFC-0017's sets.
- The chat's tool timeout in Open WebUI and LibreChat, and so whether long documents need jobs (§5).
- Keys, ports and the service's own budget: minted and recorded when it is built (`mint-credential`,
  `docs/recipes/agent-access.md`); a new port on the mini needs the operator's go.

## Alternatives considered

- **Each caller does its own splitting** (today's pipeline): three copies of the same logic, and the chat's agent
  stitching documents badly.
- **Whole documents in one call:** the DGX models serve 4,096 tokens and are trained on short text; one failure loses
  the document (RFC-0017 §7 option C).
- **A model alias only, no service:** callers would still need to know the engine's format and do the document work.

## Discussion

- 2026-11-04 — The operator's idea: translation as a tool for other AIs and harnesses (`docs/wip/translation-service-plan.md`).
- 2026-12-11 — The operator: when the DGX engine is down, LiteLLM falls back to a cloud model, local first, as for
  vision and chat (§7, decided).
- 2026-12-11 — The operator: the service is a separate problem from the bake-off and comes next; the chat should
  send "translate" to it and get the whole translation back. Drafted from the 2026-11-04 plan and RFC-0017 §7 and §11.
- 2026-12-11 — The advisor (Fable 5.1) reviewed this RFC; the operator accepted the review: the glossary and repairs
  go to an instruction-following editor alias; no source context for LMT-60; the cloud fallback per caller, with the
  podcast pipeline on a no-fallback alias; a `translate` model alias first; the `/tokenize` check before code.
