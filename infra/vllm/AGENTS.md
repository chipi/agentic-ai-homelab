# AGENTS.md — infra/vllm/ (scoped rules)

Loaded when working under `infra/vllm/`. Layers on top of
[`../AGENTS.md`](../AGENTS.md) and the DGX rules in
[`../dgx/AGENTS.md`](../dgx/AGENTS.md); never duplicates or contradicts them.

`infra/vllm/` holds the local vLLM compose stacks — the serving model
(`coder-next`), the eval/sweep model (`autoresearch`), an Open WebUI front end,
and a `template/` to copy for new stacks. The rules here are the conventions
shared across those stacks.

`vision/` is the one stack that is not vLLM: llama.cpp's llama-server serving
gemma4:12b (the chat route's image reader, :8006, `VISION_API_KEY`, 2026-12-07).
A deliberate exception: a ~10 GiB fixed footprint and the GGUF already on the DGX.
It runs only in GPU mode `prod`, beside prod-vllm and translate, and
`gpu-mode-swap.sh` drops the page cache before starting it (an out-of-memory once
froze the box, #63); never start it by hand in another mode.

## Port and key conventions

- **The serving vLLM listens on `9000`** (`coder-next` and `openwebui` target
  it); the autoresearch sweep vLLM uses `8003` (matches
  `GPU_MODE_RESEARCH_PORT` in `gpu-mode-swap.sh`). Keep new stacks on this
  convention.
- **`VLLM_API_KEY` is a real per-stack secret**, one distinct value per stack,
  living only in that stack's untracked `.env` on the DGX. Clients send it as
  `Authorization: Bearer`. `buddy-is-the-king` survives only as the compose
  fallback / `.env.example` placeholder (so the secrets-scan allowlist stays
  accurate) — it is not a live key. `HF_TOKEN` (gated model downloads) is the
  other real secret, also `.env`-only. Tailnet-only endpoints, so this is
  defence-in-depth, not internet-facing.

## GPU coordination is not optional

One GB10 GPU cannot host two vLLMs at once. Before bringing any stack up, switch
modes with `gpu-mode-swap.sh` per [`../dgx/AGENTS.md`](../dgx/AGENTS.md) — never
start a second vLLM while another holds the GPU.

## GPU memory sizing

`--gpu-memory-utilization` has a hard ceiling of **0.78** on GB10 unified memory
(above starves the host; **0.92 OOM-crashes — never use it**). Right-size per
workload, not by default: single-request sweeps need far less KV cache than
concurrent serving. Methodology + per-model values:
[`gb10_serving/KV_CACHE_SIZING.md`](https://github.com/chipi/podcast-scraper-eval-data/blob/master/autoresearch/gb10_serving/KV_CACHE_SIZING.md) (private eval-data repo).

## Adding a new stack

Copy [`template/`](template/) — it carries the shared env wiring, the healthcheck,
and the repo-root `.env` convention. Record non-obvious model/param choices as a
dated note under `<stack>/decisions/` (see [`gb10_serving/decisions/`](https://github.com/chipi/podcast-scraper-eval-data/tree/master/autoresearch/gb10_serving/decisions)).
