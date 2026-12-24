# infra/x3 — the X3 workstation

What runs on the X3 (`omarchy`, 100.92.54.65) for the homelab, and how. Rules for agents:
[`AGENTS.md`](AGENTS.md). Deploy, status, logs and undo: `docs/recipes/x3-deploy.md`.

> **2026-12-07:** the X3's GPU failed (amdgpu SMU init fails at boot; it boots with `nomodeset` and has no GPU), so `ollama` and `llama-vision` were stopped and disabled. To restore them once the GPU works: `systemctl --user link <the unit file in infra/x3/>` and `systemctl --user enable --now <unit>`. The image reader moved to the DGX (llama-vision, `infra/vllm/vision`, :8006, GPU mode prod only; LiteLLM's `vision` falls back to `vision-cloud` in other modes), and Chat's `assistant` now goes to the DGX prod-vllm, then `assistant-cloud`.

| Service | What | Where |
|---|---|---|
| `ollama` (user unit; `ollama-assistant` before 2026-11-19) | the X3's one Ollama, for whatever needs a local model; it preloads and keeps LiteLLM's assistant model, `qwen3:30b-a3b-instruct-2507-q4_K_M`, 64k context (65536; Home Assistant asks for the same, or Ollama reloads), kept loaded | `100.92.54.65:11435` (tailnet only; the mini reaches it, nothing else) |
| `alloy-research` (user unit) | the X3 collector: host and GPU metrics, the Ollama logs, the eval stack's logs and metrics | `infra/observability/hosts/x3/` |
| `x3-host` (user timer, every minute) | `x3-host.sh`: the container inventory (shared `mini-metrics/ctr.py`, `box="x3"`), `service_up{box="x3"}` for Ollama (`service="ollama"`) and the collector, and the 50 MB cap on Ollama's log; pushed to VictoriaMetrics over the tailnet | `infra/x3/x3-host.{sh,service,timer}` |
| `dir-usage` (user timer, hourly) | `dir-usage.py`: disk usage two levels under `/work` and the home, total and btrfs-exclusive bytes, top 20 per root (`host_dir_bytes{box="x3"}`), for flotilla's disk cases (RFC-0018); idle I/O priority, 30 min cap per root | `infra/x3/dir-usage.{py,service,timer}` |
| `dev-engine-prune` (user timer, Sundays 03:17) | `dev-engine-prune.sh`: on the X3's dev engine (context `dev`), removes build cache unused for 14 days and images no container uses that are beyond their repository's 2 newest and 14+ days old; never containers or volumes, which the report lists for their owners. `--dry-run` previews. Report: `~/.local/state/dev-engine-prune/<date>.txt` | `infra/x3/dev-engine-prune.{sh,service,timer}` |
| `flotilla-host` (system unit, flotilla's) | flotilla's host agent `x3`: a read-only allowlist (disk, memory, processes) that flotilla's cases run through, as `_flotilla`; installed by the operator from flotilla, not from this repo | `/etc/flotilla-host/`; [flotilla-fleets `docs/host-agents.md`](https://github.com/chipi/flotilla-fleets/blob/main/docs/host-agents.md) |
| `assistant-ui-eval/` (compose) | LibreChat and Open WebUI side by side, until the UI decision; both on `assistant` with the same system prompt | loopback, published by `tailscale serve` on 8443/8444 |

The assistant's system prompt has one source, `assistant-ui-eval/system-prompt.txt` (versioned here).
Edit it, then run `./apply-ui-config.py` in that directory: it writes LibreChat's "Homelab assistant" agent and default spec
and Open WebUI's `assistant` model, with the same tools in both (Grafana MCP, and the hub status from `infra/homelab-home/config/openapi.json`), and checks what each stored.

`ollama` is the only Ollama on the X3 (operator, 2026-11-19; renamed from `ollama-assistant` the same day): the eval harness's ad-hoc
instance on `127.0.0.1:11434` was stopped that day. Its model directory, `~/.ollama/models`, still holds
the harness's other models; the GPU memory rule is in `AGENTS.md`.

The LiteLLM alias `assistant` on the mini sends to this model first and falls back to
`assistant-cloud` (the same model on OpenRouter) when the X3 does not answer.

Using it from a coding harness (Claude Code as an external model, opencode): what works, what does not,
and the tested setup are in [`docs/recipes/local-models-in-harnesses.md`](../../docs/recipes/local-models-in-harnesses.md).
