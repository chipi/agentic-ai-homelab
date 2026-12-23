# AGENTS.md — infra/ (scoped rules)

Loaded when working under `infra/` and below. Layers on top of the
repo-root [`AGENTS.md`](../AGENTS.md); never duplicates or contradicts it.

`infra/` holds the deployable stacks — docker composes, the observability
pipeline, and the local vLLM configs, plus the DGX operator scripts. The
rules here are about *how those stacks are run and kept up to date in
place*.

## Run docker composes from the repo in place

No copy-out to `~/docker-compose/...` — run each stack where it lives so its
`.env` and relative paths resolve (the run-from-repo migration, commit
`fa24a27`). Recipes that still tell you to copy out are stale — fix the doc when
you hit it, don't leave a TODO.

`.env` location is **per-stack**, not uniform:

- **`coder-next`, `openwebui`** read the **repo-root `.env`** (`../../../.env`) —
  the shared serving-vLLM secrets (`HF_TOKEN`, `VLLM_API_KEY`; see the root
  `.env.example`).
- **`observability`, `template`** keep a **stack-local `.env`**
  (their own secrets / tuning — observability's
  `REMOTE_WRITE_URL` + Grafana admin password, and its `backend/.env`). Each
  ships a co-located `.env.example`.

## Run operator scripts from the repo too — symlink, don't copy

`~/bin/foo` is a symlink into `infra/dgx/bin/foo.sh`, so `git pull` ships
updates without re-installing. Co-located README next to each script
carries the agent-invocation contract.

## DGX work has deeper scoped rules

Working in `infra/dgx/` or invoking a local vLLM? Read
[`dgx/AGENTS.md`](dgx/AGENTS.md) first. Short version: GPU contention
between the coder-next and autoresearch vLLMs (autoresearch now in chipi/infra) is real — running both
OOMs — so verify the right mode is active before pointing a tool at a
local endpoint (`http://<dgx>:9000/v1`, `:8003/v1`):

```bash
~/bin/gpu-mode-swap.sh --mode-only
```

## What lives here

- `dgx/` — DGX-host operator scripts + GPU mode coordination (own AGENTS.md)
- `observability/` — self-hosted metrics/logs/traces: Alloy collectors + the
  VictoriaMetrics/Grafana `backend/` on the Mac mini (not Grafana Cloud, not
  the DGX)
- `glitchtip/`, `langfuse/`, `umami/` — error tracking, LLM tracing, web
  analytics — all on the Mac mini hub
- `searxng/` — web search for the chat route (SearXNG, on `svc-1` behind the mini's Caddy, ADR-0016)
- `n8n/` — the plumbing tool between the company's tools and flotilla (flotilla
  RFC-0014), on the mini, internal networks only
- `mini-metrics/`, `dgx-scrape/`, `homelab-home/` — mini launchd collectors +
  the tailnet start page
- `vllm/` — local vLLM compose stacks (coder-next, judges) on the DGX, plus `vision/`
  (llama.cpp, not vLLM: the image reader, prod mode only); prod-vllm,
  translate and autoresearch live in chipi/infra `infra/ai/vllm/`
