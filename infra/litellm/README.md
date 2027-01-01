# LiteLLM — the homelab LLM gateway

One OpenAI-compatible endpoint (`http://homelab:4001/v1`) in front of every
LLM provider; **providers are config, consumers never change**. First-class
homelab service (not fleet-scoped): the agent fleets are the first
consumers, any project can be next. Design lineage: RFC-0001 (the original
LiteLLM↔Langfuse capture proposal) resurrected by ADR-0008's fired trigger
("going beyond OpenRouter"); operator decision 2026-07-25.

## The contract: aliases, not provider names

Consumers call **aliases** (`fleet-triage-flash`, `homelab-pro`, …). The
route behind an alias (OpenRouter today; direct DeepSeek / Moonshot / Z.ai /
US providers tomorrow) is swapped in `config.yaml` without touching any
consumer, eval stamp, or rate table. Adding a provider = add its key to
`.env` + point the alias's `litellm_params.model` at it + `docker compose
up -d` (recreates litellm only). A change to `config.yaml` ALONE is not a compose
change, so `up -d` leaves the running container on the old config: use
`docker compose restart litellm`, then confirm with `GET /model/info`
(2026-10-13: `up -d` reported nothing to do and the new alias was absent until the restart).
A restart is a cold start of about 2 minutes (2026-11-03: 17:31:15 → 17:33:12Z before `/health/liveliness` answered), and calls in that window fail: restart at a quiet moment.

**Config drift — the file is not the whole truth.** Two ways aliases land: (a)
committed in `config.yaml` (the `homelab-*` / `fleet-*` set, reconciled to the
deployed gateway on 2026-08-05 — `num_retries` is 6), and (b) added at runtime via
the admin API (`/model/new` → stored in Postgres) which does **not** write back to
`config.yaml`. So the live gateway can serve models absent from the file. Source of
truth for what's actually routable = **`GET /model/info`**; treat `config.yaml` as
the versioned baseline, not the complete live list.

## Bring-up (svc-1, in-place from the deploy checkout)

On `svc-1` since 2026-12-24 08:30Z (ADR-0016 wave 3): the gateway publishes port 18070 on `svc-1`'s tailnet address,
which the mini's Caddy (`https://litellm.tail6d0ed4.ts.net`) and the mini's `:4001` forward (`infra/svc1-forward`) reach.
So `http://homelab:4001/v1` still works for prod, the DGX and the mini's env files, and the curl examples below run on
the mini unchanged. Postgres is on 18071 for the mini's Grafana. The mini's stopped copy is the rollback until
2026-12-31.

```sh
cd /srv/deploy/agentic-ai-homelab/infra/litellm
cp .env.example .env   # fill per comments; chmod 600 .env. On svc-1: LANGFUSE_HOST and SENTRY_DSN on svc-1's 18061 and 18060
docker compose -f docker-compose.yml -f docker-compose.svc-1.yml up -d
curl -s http://100.108.94.75:18070/health/liveliness   # -> "I'm alive!"
```

**Restore** (`svc-1`'s nightly backup holds `litellm-postgres.sql.gz`, a plain `pg_dump`): create Grafana's role first
(`CREATE ROLE grafana_ro LOGIN PASSWORD '<LITELLM_PG_RO_PASSWORD>'`), since a dump has no roles; without it the
dump's 79 `GRANT`s to it fail. Tested 2026-12-24: snapshot 0d3151f1 restored with the live row counts (33 keys,
217,454 spend logs, 37 models).

## Virtual keys (per-consumer budgets — the money backstop)

**Alibaba first where a model is on both (operator, 2026-12-30).** Every key that allows an OpenRouter alias whose model
the Alibaba token plan also serves now allows the matching `ali-*` alias too, and callers should prefer it: 14 keys,
nothing removed (`robotics-language`, `fintel-dgx-dev`, `proj-podcast-dev`, `eval-harness`, the fleet and eval-fleet
keys, and three old podcast acceptance and validation keys). The pairs: `*-flash-0731` -> `ali-deepseek-v4-flash-0731`;
`*-pro`, `*-triage-pro`, `eval-deepseek-pro` -> `ali-deepseek-v4-pro`; `eval-deepseek-41flash` -> `ali-deepseek-v41-flash`;
`fleet-bugfix-reviewer`, `homelab-glm` -> `ali-glm-52`; `podcast-qwen38-max` -> `ali-qwen38-max`; `eval-qwen-37max`,
`eval-qwen-37plus`, `eval-qwen-flash` -> `ali-qwen37-max`, `ali-qwen37-plus`, `ali-qwen38-flash`. The `ali-*` aliases
cost $0 here (a prepaid token plan), so a key's budget does not cap them; the plan's own quota does. The OpenRouter
aliases stay as the fallback. A new key that gets an OpenRouter alias with an `ali-*` twin gets the twin too.

**Capping an `ali-*` model's reasoning (tested 2026-12-30).** The `ali-*` aliases reach Alibaba's Anthropic-style API, so the
control is Anthropic's `thinking` field, sent with `"allowed_openai_params": ["thinking"]` (without it LiteLLM refuses the
field with a 400 for models it doesn't know take it). `{"type": "enabled", "budget_tokens": N}` caps reasoning on
`ali-deepseek-v4-pro`, `ali-glm-54` and `ali-qwen38-flash` (on 17 qwen38-flash inputs that had spent ~7,800 tokens
reasoning, a 2048 budget held them to 298-1,268); keep `max_tokens` above the budget plus the answer. `{"type": "disabled"}`
turns it off on deepseek and qwen38-flash; Alibaba refuses it for glm-54. Don't use `reasoning_effort`: `"none"` made
deepseek reason through the whole limit and answer nothing.

Minted with the master key; consumers NEVER get the master key. The keys live in
LiteLLM's **postgres** (`LiteLLM_VerificationToken` table), so a DB reset /
stack-recreate **wipes them** — after which the fleet 401-floods (see recreate
note). Current consumers:

| key_alias | models | max_budget (lifetime) | consumer |
|---|---|---|---|
| `fleet-triage` | `fleet-triage-flash`, `fleet-triage-pro`, `fleet-triage-local` (the DGX vLLM, $0; added 2026-11-16 for M2a, proven 200 in 0.31 s) | $2 a day (budget_duration 1d; from $50 lifetime on 2026-11-17, $1 then $2 a day, operator's go; spend reset to 0 the same minute, or the $10.78 already spent would have blocked it until midnight UTC) | flotilla's triage routine (`triage/cycle`, the signal-fleet triager; `OPENROUTER_API_KEY` in `~/signal-fleet/fleet-gateway.env`) |
| ~~`fleet-bugfix`~~ | `fleet-bugfix-flash`, `fleet-bugfix-pro`, `fleet-bugfix-reviewer` | $100 | **revoked 2026-11-17** (operator's go): the shared bugfix-fleet key, replaced by the per-routine `fleet-bugfix-fix` and `fleet-bugfix-fix-podcast`; last call 2026-11-16 18:16:48Z ($5.08 spent). Stale copies of its value (`~/flotilla/config/bugfix-model.key`, `LITELLM_FLEET_BUGFIX_KEY` in `~/signal-fleet/fleet-gateway.env`) now get 401 |
| `hub-briefing` | `assistant`, `assistant-cloud` | $2 | the hub's morning briefing (`infra/homelab-home/src/briefing-job.js`), key in `~/hub-briefing-litellm.env` (mode 600); minted 2026-11-03. `assistant-cloud` is Qwen3.8-Flash on the operator's Alibaba token plan (`DASHSCOPE_API_KEY_BAKEOFF`) since 2026-12-04; before, it billed the OpenRouter key `assistant-cloud` |
| `grafana-llm` | `assistant` | $2 | Grafana's LLM app (titles, descriptions, change summaries on 11.6), key in `~/grafana-llm-litellm.env` and Grafana's `.env` as `GRAFANA_LLM_LITELLM_KEY`; Grafana calls `litellm:4000` on `litellm_default`; minted 2026-11-04 |
| `eval-fleet-triage` | `eval-fleet-triage-pro` | $24 as enforced, about $12 real (from $5 2026-11-17; to $12, $16, then $24 2026-11-21, bar 2; the counter reads it at about 2x its DB spend; undo max_budget 12) | the fleet session's eval-harness triage arms (signal-fleet changes replayed over `orrery_triage_v1_labelled`), key in `~/eval-fleet-triage-litellm.env` on the mini and on the X3 (mode 600); minted 2026-11-04 |
| `harness-bakeoff` | the 11 `bakeoff-*` aliases (DeepSeek flash and v4-pro; Kimi k2.7-code-highspeed, k2.7-code and k3.1-pro; Z.ai glm-5.3-flash, glm-5.2 and glm-5.3; Qwen 3.8-flash, 3.7-plus and 4-max on the token plan; `bakeoff-x3-qwen3-30b`, the X3 Ollama's qwen3:30b, removed 2026-12-19 after the X3's GPU failed) plus `dgx-coder-next` | $50 | the coding-harness bake-off (private repo chipi/harness-bakeoff, eval-harness 0.8, Harbor): Claude Code on the X3 and in Harbor's task containers, through this gateway's Anthropic endpoint (`/v1/messages`). **The only key allowed the `bakeoff-*` models**, which run on the operator's own coding keys (`*_API_KEY_BAKEOFF` in this stack's `.env`; operator 2026-11-20: one choke point). Traces go to the Langfuse project `harness-bakeoff` (the key's `metadata.logging`). Key in `~/harness-bakeoff-litellm.env` on the mini and `~/.config/harness-bakeoff/litellm.env` on the X3 (mode 600); minted 2026-11-20 for `dgx-coder-next` ($5), widened the same day (operator's go); proven: all 13 aliases 200 on `/v1/messages`, `fleet-triage-flash` 403 |
| `ali-tryout` | the `ali-*` aliases: every chat model on the Alibaba token plan | none needed ($0 a call; the plan's quota is the limit) | trying the plan's models in claude-gw, opencode and pi on the X3 and a laptop ([`infra/ali-tryout/`](../ali-tryout/README.md)). Key in `~/ali-tryout-litellm.key` on the mini (mode 600); `install.sh` copies it to `~/.config/ali-tryout/litellm.key` per machine |
| `podcast-ontology` | the 16 `ali-*` aliases (Alibaba token plan, $0 a call) | $0.01, a guard | podcast_scraper's ontology session, reading documents; key in `~/podcast-ontology-litellm.env` on the mini (mode 600); minted 2026-12-30 |
| `chat-bakeoff` | ~~`chatbake-qwen3-30b-ollama`~~ (the X3 Ollama baseline arm, removed 2026-12-19: the X3's GPU failed), `chatbake-qwen3-30b-dgx-vllm` and `chatbake-qwen3-30b-dgx-ollama` (the same baseline on the DGX: prod-vllm NVFP4, and the X3 Q4_K_M file on the DGX Ollama; added 2026-12-07), `chatbake-grader-claude` (Claude Sonnet 5.5), `chatbake-grader-gemini` (Gemini 4 Neon; it reasons first, so give it room: max_tokens 2000); grader candidates under calibration (RFC-0014): `chatbake-grader-dsflash` (DeepSeek V4 Flash), `chatbake-grader-glm` (GLM-5.3) and `chatbake-grader-dspro` (DeepSeek-V4-Pro), all three on the Alibaba token plan ($0 a call) | $30 | the chat model bake-off (private repo chipi/chat-bakeoff, eval-harness 0.9, RFC-0013). Key in `~/chat-bakeoff-litellm.env` on the mini, `~/.config/chat-bakeoff/litellm.env` on the X3 and the project's gitignored `.env` (mode 600); minted 2026-12-04 (operator's go: the $30 cap). Proven: both graders 200, `assistant` 403 |
| `podcast-quant-eval` | the judges `chatbake-grader-glm`, `chatbake-grader-dsflash` and `chatbake-grader-dspro` (Alibaba token plan, $0 a call) and `chatbake-grader-claude` (calibration only, priced) | $5 (a guard; the plan judges are $0) | the eval session's comparison of prod-vllm checkpoint builds (NVFP4, AWQ, Qwen FP8) on the podcast pipeline's stages (RFC-0014; NEXT_STEPS). Key in `~/podcast-quant-eval-litellm.env` on the mini and `~/.config/podcast-quant-eval/litellm.env` on the X3 (mode 600, `LITELLM_API_BASE` this gateway's tailnet URL); traced in the default Langfuse project `agents`. Minted 2026-12-08 (operator's go), widened the same day to dspro and Claude. Proven: all four 200, `assistant` 403. The judging standard every project follows (operator, 2026-12-08): these plan judges through this gateway, calibrated against Claude first |
| `vision-bakeoff` | the `visionbake-*` aliases: `visionbake-gemma4-12b-dgx` (the DGX reader, :8006), `visionbake-qwen4-max`, `visionbake-dsv41flash`, `visionbake-qwen38flash` (Alibaba token plan, $0 a call), and `visionbake-claude-fable`, `visionbake-gemini-argon`, `visionbake-gpt-astra` (OpenRouter, priced, calibration only) | $15 (operator, 2026-12-09) | chipi/vision-bakeoff, the image-reader bake-off (RFC-0015). Key in `~/vision-bakeoff-litellm.env` on the mini and `~/.config/vision-bakeoff/litellm.env` on the X3 (mode 600, `LITELLM_BASE_URL` this gateway's tailnet URL). Minted 2026-12-09; the aliases added at runtime (`/model/new`) the same day, so live and file agree |
| `translation-bakeoff` | the `transbake-*` aliases: `transbake-qwen3-30b-dgx` (prod-vllm on the DGX, :8003), `transbake-qwen4-max`, `transbake-dsv41flash` (Alibaba token plan, $0 a call). TranslateGemma is reached through the `/v1/translate/v1/*` pass-through, as production does, not through this key | $1, a guard; every alias is $0 (operator, 2026-12-10) | chipi/translation-bakeoff, the translation engine bake-off (RFC-0016). Key in `~/translation-bakeoff-litellm.env` on the mini and `~/.config/translation-bakeoff/litellm.env` on the X3 (mode 600). Minted 2026-12-10; the aliases added at runtime (`/model/new`) the same day, so live and file agree |
| `eval-fleet-bugfix` | `fleet-bugfix-flash`, `fleet-bugfix-reviewer` | $15 (from $12 on 2026-11-17 at $11.52 spent, operator's go; $3 then $12 on 2026-11-16) | the fleet session's offline bug-fix evaluation (fleet-eval-data `projects/bugfix-eval`), key in `~/eval-fleet-bugfix-litellm.env` on the mini and on the X3 (mode 600); minted 2026-11-16 |
| `fleet-bugfix-fix` | `fleet-bugfix-flash`, `fleet-bugfix-reviewer` | $1 a day (`budget_duration: 1d`; from $5, 2026-11-16) | flotilla's `bugfix/fix` alone (per-routine key: exact spend, a hard stop); key in `~/flotilla/config/litellm-fleet-bugfix-fix.env` on the mini (mode 600); minted 2026-11-16; configured the same day in flotilla's `flotillad.yaml` (gateway `gateway-bugfix-fix`, key file `/run/flotilla/model-fix.key`); no worker call on record by 2026-11-17 (its 2 calls, one success and one refusal within 3 s of the mint, are the mint's proof; the bugfix fleet is stopped) |
| `fleet-bugfix-fix-podcast` | `fleet-bugfix-flash`, `fleet-bugfix-reviewer` | $1 a day (`budget_duration: 1d`; from $5, 2026-11-16) | flotilla's `bugfix/fix-podcast` alone (per-routine key: exact spend, a hard stop); key in `~/flotilla/config/litellm-fleet-bugfix-fix-podcast.env` on the mini (mode 600); minted 2026-11-16; configured the same day in flotilla's `flotillad.yaml` (gateway `gateway-bugfix-fix-podcast`, key file `/run/flotilla/model-fix-podcast.key`); no worker call on record by 2026-11-17 (its 2 calls, one success and one refusal within 3 s of the mint, are the mint's proof; the bugfix fleet is stopped) |
| `assistant-ui-eval` | `assistant`, `ali-auto` (Open WebUI's "Chat (Alibaba auto)", added 2026-12-04, $0 a call) | $3 | the two chat UIs under evaluation on the X3 (`infra/x3/assistant-ui-eval/`), key in `~/assistant-ui-eval-litellm.env` on the mini and the stack's `.env` on the X3 (mode 600); minted 2026-11-03, `assistant` only since 2026-11-03 (the failover still works: a fallback model need not be on the key), expires 2027-11-03; revoke when the UI decision is made |
| `proj-podcast-dev` | `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` (the DGX alias, named as the real model id), and since widened to `podcast-qwen`, `podcast-qwen38-max` and `podcast-pro` (OpenRouter, paid) | $25 (raised from $1 on 2026-10-22, when the paid aliases came in) | podcast_scraper dev on the DGX profiles (`dev_dgx_full`): laptop → this gateway → the DGX vLLM, so dev calls reach Langfuse like prod's (podcast_scraper#2342). Minted restricted to the DGX alias; it no longer is (live key read 2026-12-16), so a run that must stay at $0 names the DGX alias itself. Minted 2026-10-13, but its value was never stored, so it was deleted unused (spend 0) and re-minted 2026-10-17 with the same settings and logging. **The value lives in `~/podcast-litellm-dev.env` on the mini** (`LITELLM_API_KEY`, `LITELLM_API_BASE`, mode 600); copy it into a checkout's gitignored `.env`. Store a key's value the moment you mint it: LiteLLM shows it only once |
| `proj-podcast-dev` logging | — | — | The key carries `metadata.logging` (Langfuse `callback_vars`) so its calls are traced in the **`podcast-dev`** project, not `agents` (per-key logging is not Enterprise-gated in LiteLLM 1.96; verified 2026-10-13). Keyless pass-throughs (`/tokenize`, `/v1/translate/...`) go to this gateway's default project, `agents`. |
| `fintel-dgx-dev` | the same as `proj-podcast-dev`: `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` (DGX), `podcast-qwen`, `podcast-qwen38-max`, `podcast-pro` (OpenRouter, paid) | $25 | fintel's dev runs (chipi/fintel); `max_parallel_requests` 4, because prod's nightly uses the same DGX model. Key in `~/fintel-litellm-dgx.env` on the mini, copy on the MacBook. Traces to Langfuse `fintel-dev`. Minted 2026-12-24 |
| `eval-harness` | the `eval-*` aliases (40 models on the key on 2026-10-30; `/key/info` lists them) | $100 / 30d | [chipi/eval-harness](https://github.com/chipi/eval-harness) — golden references + model sweeps (`LITELLM_BASE_URL` + `LITELLM_API_KEY` in its `.env`). The key name stays `eval-harness`; only the consumer moved. |
| `eval-harness-release` | `eval-gpt-mini`, `eval-claude-haiku` | $1 | eval-harness's release checks (a few real calls through its litellm provider); key in `~/eval-harness-release-litellm.env` on the mini and `~/.config/eval-harness/release-litellm.env` on the X3 (mode 600); minted 2026-11-26 (operator's go) |
| `robotics-brain` | `robot-vlm`, `robot-planner` (both `openrouter/qwen/qwen3-vl-30b-a3b-instruct`) and `robot-vlm-gemma` (`openrouter/google/gemma-4-26b-a4b-it`, the second model to compare; "A red square." in 0.93 s), all on the eval OpenRouter key: open weights, so phase 2 can serve them from the DGX | $10 / 30d | chipi/robotics-lab's robot brain (phase 1, operator's go 2026-11-13). Key in `~/robotics-brain-litellm.env` on the mini and on the X3 (mode 600). Proven: 200 on `robot-vlm`, 403 on `fleet-triage-flash`, and an image answered ("Red square.") through both aliases in 0.72 s and 2.08 s (one call each) |
| `robotics-language` | `robot-planner`; since 2026-12-29 also `eval-gemma-31b`, `homelab-flash-0731`, `eval-deepseek-pro` (computer vision's world-designer test, operator's go; each proven 200 with `x-litellm-response-cost`, an outside alias 403); and two $0 DB aliases (`/model/new`, no restart) for the same test on the DGX: `robot-gemma4-12b-local` (`openai/gemma4:12b` on llama-vision :8006, context 16384 since 2026-12-29; proven 200 on a 13,913-token prompt in 7.1 s; LiteLLM sends no `x-litellm-response-cost` for it) and `robot-gemma4-31b-local` (`ollama_chat/gemma4:31b` on :11434, `num_ctx` 16384; answers only in `research-ollama` mode) | $5 per 30 days | Mission Control's planner (robotics lab), and computer vision's free-text world designer. Minted 2026-12-25 on the operator's go; files `~/robotics-lab/language-litellm.env` on svc-1 and the X3. LiteLLM's budget-exceeded reply, recorded by the lab with a throwaway key (minted and revoked the same day): HTTP 429, `error.type` `budget_exceeded`, the message names the key alias and its last four characters |
| `crfc009-replay` | `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` only ($0, the DGX) | $1, expires 2027-01-08 | Eval's CRFC-009 storyline seed replay (operator, 2027-01-01); a bare-key file on the X3. **Revoked 2027-01-01** after 258 calls ($0); the file deleted |
| `robotics-vision` | `robot-vlm`, `robot-er2` (`gemini/gemini-robotics-er-2-preview`, Google directly on the operator's paid-tier `GEMINI_API_KEY`), and `robot-gemma4-12b-local` ($0, the DGX; 2026-12-30) | $10 per 30 days (from $5 on 2026-12-30) | The robotics lab's vision segment. Minted 2026-12-25; files `~/robotics-lab/vision-litellm.env` on svc-1 and the X3. Proven 2026-12-25 after the operator funded the Google project (it had answered 402 "prepayment credits are depleted" before): a 64x64 red-square image returned `[{"point": [500, 500], "label": "red square"}]` inside a ```json fence, HTTP 200 in 1.5 s |
| `claude-automation` | `claude-auto-haiku`, `claude-auto-sonnet`, `claude-auto-opus` (Anthropic API, Ultra plan A's credits, `ANTHROPIC_API_KEY_AUTOMATION`) | $190 every 30d (`budget_duration`) | unattended automation: flotilla fleets, the PR-gate, Agent SDK jobs (not Claude Code: the credits do not cover it). Key in `~/claude-automation-litellm.env` on the mini (mode 600). Minted 2026-12-12 (operator's go); all three aliases 200, the evals aliases 403 |
| `claude-evals` | `claude-eval-haiku`, `claude-eval-sonnet`, `claude-eval-opus` (Ultra plan B's credits, `ANTHROPIC_API_KEY_EVALS`) | $190 every 30d | evals and bake-offs: graders, judges, eval-harness. Key in `~/claude-evals-litellm.env` on the mini (mode 600). Minted 2026-12-12; the automation aliases 403. Credits expire each billing cycle with no rollover; with no card on the Console orgs, requests stop when they run out |
| `summary-cup-2026-12` | ali-* (all 15 Alibaba token-plan aliases, $0) and the 33 OpenRouter eval-* aliases (every eval-* whose upstream is OpenRouter, from the gateway's /model/info, less eval-fleet-triage-pro) | $75 (raised from $25, operator 2026-12-21; the OpenRouter cap for the cup; the ali-* calls are $0) | the eval session's summary-model cup. Since 2026-12-21 also five runtime (DB) aliases, each pinned to one OpenRouter provider with `allow_fallbacks: false` so repeats hit the same upstream: `cup-muse-spark-open` (BaseTen fp4), `cup-nemotron3-ultra` (CoreWeave bf16 until 2026-12-22, when OpenRouter dropped that endpoint; now DeepInfra `deepinfra/fp4`, $0.50/$2.20 per M tokens, operator's choice, re-pointed with `/model/update` and proven with one call served by DeepInfra), `cup-qwen38-2-4t` (Alibaba), `cup-kimi-k31-pro` (Moonshot AI mxfp4), `cup-mistral-large-4` (Mistral); added with `/model/new`, no restart; each proven with one call that OpenRouter served from the pinned provider. Also `ali-deepseek-v41-flash-1214` (2026-12-21; DeepSeek V4.1 Flash 1214 on the Alibaba plan, $0). It thinks by default. To turn thinking off through the gateway, send `"thinking": {"type": "disabled"}` together with `"allowed_openai_params": ["thinking"]` on `/v1/chat/completions` (without it LiteLLM answers 400 UnsupportedParamsError), or `thinking` disabled on `/v1/messages`; `reasoning_effort` is refused (400). All three tested. Also `cup-dgx-incumbent-prod` (2026-12-21): prod's model as served (`hosted_vllm/NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` on the DGX :8003, num_retries 0, no fallback), the cup's baseline and its one-time transcript cleaning; calls only in the operator's window, 16:00-19:00 UTC, sequential (prod's vLLM was idle in most of those hours over 14 days; its nightly batch runs 01:00-05:00 UTC). `cup-dgx-granite42-8b-bf16` and `cup-dgx-gemma4-26b-a4b-bf16` (2026-12-21): cup entrants on the DGX :8003, served by the `research-vllm` GPU mode with the model set in that stack's .env (chipi/infra `infra/ai/vllm/autoresearch`, `RESEARCH_MODEL`/`RESEARCH_REVISION`, and `RESEARCH_EXTRA_ARGS` since chipi/infra #170 for flags such as Gemma's text-only `--limit-mm-per-prompt` or `--reasoning-parser granite`/`gemma4`), num_retries 0, no fallback; they answer only while that mode serves them (each swap is the operator's go). Key in `~/summary-cup-2026-12-litellm.env` on the mini and the X3 (mode 600). Traces to Langfuse `eval-cup`. Minted 2026-12-21 |
| `summary-cup-2026-12-judges` | `claude-auto-haiku`, `claude-auto-sonnet`, `claude-auto-opus` (Ultra plan A's credits, shared with `claude-automation`); `cup-judge-gpt-mini` (OpenRouter `openai/gpt-5.4-mini`, pinned to OpenAI, no fallback); `cup-judge-deepseek` (the Ali plan's `deepseek-v4-pro-0813` with thinking off: `thinking: {type: disabled}` plus `allowed_openai_params: [thinking]` in its litellm_params, without which chat calls fail with UnsupportedParamsError; tested on chat and messages) | $175 (raised from $100, operator 2026-12-21; OpenAI spend at most $20 by the operator's rule, tracked by eval since a key has one budget) | the cup's judges: Sonnet primary, DeepSeek second ($0 on the Ali plan), GPT mini as a check. A second key because a key has one budget (per-model budgets are Enterprise-only), so the entrants' OpenRouter cap could not sit beside the judges. Key in `~/summary-cup-2026-12-judges-litellm.env` on the mini and the X3. Minted 2026-12-21; both cup-judge-* aliases are runtime (`/model/new`), not in config.yaml |
| `stage-cl` | `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` only (the DGX) | $0.01 cap, $0 spend: DGX models only (the operator). A cap of exactly $0 reads spend $0 as exceeded, so /v1/models answered 429; raised 2026-12-25 | Close Listening's stage on svc-1 (ADR-0017); traces to Langfuse `closelistening-stage`; file `~/stage-cl/litellm.env` on svc-1 |
| `stage-fintel` | `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4` only (the DGX) | $0.01 cap: DGX only (the operator, 2026-12-29) | fintel's stage on svc-1 (ADR-0017); traces to Langfuse `fintel-stage`; file `~/stage-fintel/litellm.env` on svc-1 |
| `orrery-automation` | `claude-auto-haiku`, `claude-auto-sonnet` (Ultra plan A's credits) | $50 every 30d | orrery's translation scripts and data automations, through the Anthropic SDK pointed at the gateway (`ANTHROPIC_BASE_URL=http://homelab:4001`, `/v1/messages`). Key in `~/orrery-automation-litellm.env` on the mini and `~/.config/orrery/litellm.env` on the X3 (mode 600). Minted 2026-12-15 (operator's go); `claude-auto-haiku` 200, `claude-auto-opus` and `claude-eval-haiku` 403. Not for orrery's public CI: GitHub runners cannot reach the gateway |
| (Claude eval arms) | `eval-claude-{opus,sonnet,haiku,haiku-55,sonnet-55,fable-51}`, `eval-opus-5`, `chatbake-grader-claude`, `visionbake-claude-fable` | on their own keys (`eval-harness`, `chat-bakeoff`, `vision-bakeoff`) | since 2026-12-12 these call the **Anthropic API on Ultra plan B's credits** (`ANTHROPIC_API_KEY_EVALS`), not OpenRouter: same names and models, Anthropic list prices; the four that were runtime (DB) aliases now live in `config.yaml` (DB copies deleted). Rule (operator): evals use the free credits first, OpenRouter only for models Anthropic does not serve. Their spend counts on their own keys, not on `claude-evals`; the account cap is the credit itself |

Both route to `openrouter/deepseek-v4-pro` via `OPENROUTER_API_KEY` (the shared
key) — so their spend shows on the hub's **"Lab (shared key)"** OpenRouter vertical
(and per-key via `/key/info`). `max_budget` is a hard lifetime cap (raise
deliberately = auditable top-up).

Above every virtual key sits the shared key's OpenRouter workspace (`bugfix-fleet`): its
default guardrail caps the workspace at **$30 a week** (`limit_usd`, `reset_interval: weekly`;
raised from $15 on 2026-11-17, operator's go, after the cap stopped every model on
`OPENROUTER_API_KEY` at 17:50Z with OpenRouter 403 "Budget limit exceeded (weekly limit)").
When it trips, LiteLLM's own budgets still pass and the call fails upstream. Read or change it
with the provisioning key (`infra/mini-metrics/openrouter-provisioning.env` on the mini): `GET`
or `PATCH https://openrouter.ai/api/v1/guardrails/6aeee4ca-4c5d-56d6-8e9b-d843d939a28d`.

The `eval-harness` cap was raised $20 -> $35 on 2026-09-26, and $60 -> $100 on 2026-10-30 for the
triage-model arms (operator's go): a 24-arm sweep over 200
articles stopped mid-flight at 12 arms on `budget_exceeded`. Two things to know if it
happens again — the harness's own `EVAL_MAX_COST_USD` is a PER-RUN cap and knows
nothing about this one, and the enforced figure came back as exactly 2x what
`/key/info` reported as spend, so raising by the apparent headroom under-shoots.

`eval-harness` routes on its **own** OpenRouter key, `OPENROUTER_API_KEY_EVALS` (the
operator's experiments workspace), since 2026-10-30. Until then it rode the podcast key,
on the grounds that its aliases measured podcast work; the triage-model arms measure the
fleet and outside models, so that no longer held. Every `eval-*` alias uses it: the ones in
`config.yaml` through `os.environ/`, the ones added at runtime with the key stored
(encrypted) in the DB. Keep the virtual-key cap below the OpenRouter key's own limit, so
the proxy refuses first, with an error naming the key, instead of OpenRouter returning a
402 that says nothing about which workload spent it. That workspace enforces zero data
retention: a model with no ZDR endpoint (Fable 5.1 on 2026-10-30) returns 404
"ZDR violation (guardrail)" until its guardrail is changed.

It is also the only key with a rolling `budget_duration` rather than a lifetime
cap. A sweep is repeated work, not a one-off allowance; a lifetime cap on it
just means someone raises the number every few months without reading it.

```sh
curl -s http://localhost:4001/key/generate \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" -H 'Content-Type: application/json' \
  -d '{"key_alias":"fleet-triage","max_budget":50,"models":["fleet-triage-flash","fleet-triage-pro"]}'
```

**Recreate after a DB wipe (recreation casualty).** Pass the *exact existing key
value* from `fleet-gateway.env` via the `key` field, so no consumer config changes:
```sh
curl -s http://localhost:4001/key/generate -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"key":"'"$OPENROUTER_API_KEY"'","key_alias":"fleet-triage","max_budget":50,"models":["fleet-triage-flash","fleet-triage-pro"]}'
```
Incident 2026-08-18: the colima/DB recreate wiped both keys → every triager call
`401`'d → the fleet failed **open** and filed ~90 escalations onto
`chipi/podcast_scraper`. Detect with `/key/info` called with the virtual key as the bearer (`401` = wiped; never
`?key=…`, the access log ships the URL to VictoriaLogs); a triage
call 401s with a body naming `LiteLLM_VerificationTokenTable`.

## Observability (full package, day one)

- **Langfuse**: every request traced (success+failure callbacks) into the
  dedicated `litellm-gateway` project — producer-separated from the fleets'
  own projects and from the monitored apps.
- **GlitchTip**: gateway errors via `SENTRY_DSN` (failure callback +
  runtime), project `litellm` (created via the django-shell pattern, see
  the handover).
- **Metrics**: `litellm-postgres-exporter` on `127.0.0.1:9189` (scraped by
  `svc-1`'s Alloy, `hosts/optiplex/config.alloy`); LiteLLM's own
  Prometheus endpoint is enterprise-gated upstream — spend/health truth
  lives in the DB + Langfuse, and the `litellm-gateway-down` alert probes
  the DB exporter and, since 2026-11-28, the gateway's `/health/liveliness`
  (the mini's `service_up{service="litellm"}`); either one down fires.
- **Logs**: container json logs, collected by `svc-1`'s Alloy docker pipeline.

## Consumers today

| Consumer | Key alias | Models |
|---|---|---|
| flotilla triage (`triage/cycle`) | `fleet-triage` | `fleet-triage-flash`, `fleet-triage-pro` |
| flotilla `bugfix/*` routines (stopped since 2026-11-16) | `fleet-bugfix-fix`, `fleet-bugfix-fix-podcast` (`fleet-bugfix` revoked 2026-11-17) | `fleet-bugfix-pro` |

Division of labor: **OpenRouter direct stays the lab** (bake-off, model
variety); **this gateway is production routing**. Handover / deeper ops:
`docs/wip/litellm-handover.md`.
