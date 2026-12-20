# DGX — host scripts + service map

**What it is:** operator scripts and the service inventory for the DGX-class GPU
box (tailnet `dgx-llm-1`, IP `100.69.49.126`) that hosts the local LLM/inference
stack. This directory is **host tooling**, not a compose stack — the services
themselves are managed on the DGX; the telemetry that watches them is pulled from
the Mac mini over the LAN (see [dgx-scrape](../dgx-scrape/README.md)).

## Where it runs

- **Host:** DGX, tailnet `dgx-llm-1` (100.69.49.126). SSH via Tailscale (keyless):
  `ssh ops@dgx-llm-1` (**the default — everything on the box runs as `ops`**) /
  `ssh markodragoljevic@dgx-llm-1` (personal, rarely needed).
- **Checkout location:** the DGX runs from an **ops-owned deploy checkout at
  `/home/ops/agentic-ai-homelab`** — *not* under any personal home. Everything
  (the observability stack, `gpu-mode-swap.sh`, the vLLM composes) resolves from
  there. `gpu-mode-swap.sh` is on the system `PATH` via
  `/usr/local/bin/gpu-mode-swap.sh` → that checkout, so any user runs it bare.
- **Deploy-only** — never author or commit in the DGX checkout; commit on your
  workstation, push, then `git pull` on the box as `ops` (see [`AGENTS.md`](AGENTS.md);
  the 2026-07-20 drift incident).

## Services on the DGX (as monitored)

The mini's [dgx-scrape](../dgx-scrape/README.md) TCP-health-checks these over the tailnet
(`dgx_service_up`); the DGX's own Alloy ships their metrics and logs:

| Service | Port | Notes |
|---|---|---|
| Ollama | 11434 | text LLM |
| Whisper | 8000 | ASR |
| Diarization (pyannote) | 8001 | exposes Prometheus `/metrics` (→ `job=pyannote-app`) |
| openai-whisper | 8002 | closes its port when crashed (honest down-signal) |
| MOSS | 8004 | exposes Prometheus `/metrics` (→ `job=moss-app`); saturates under load |
| cAdvisor | 8080 | container metrics (names absent, GH #1272) |
| DCGM | 9400 | GPU metrics |
| vLLM :8003 | 8003 | prod-vllm in mode `prod`; autoresearch or a judge in `research-vllm` / `judging` |
| translate | 8005 | the translation model; up in `prod` and `ollama` modes |
| vision (llama-vision) | 8006 | the chat route's image reader; `prod` mode only |
| vLLM coder-next | 9000 | mode `code` — see [vllm](../vllm/README.md) |

## Usage — GPU mode coordination

One GPU, one owner: the big models each want most of the unified memory. Coordinate with
`gpu-mode-swap.sh` **before** hitting any local model endpoint. Modes (the script's header is
the source): `prod`, `ollama`, `research-vllm`, `research-ollama`, `code`, `judging {a|b|n|x}`,
`robotics`, `free`, and `status` (read-only, the default).

```bash
~/bin/gpu-mode-swap.sh --mode-only            # which mode owns the GPU now
~/bin/gpu-mode-swap.sh code --json            # coder-next vLLM on :9000
~/bin/gpu-mode-swap.sh research-vllm --json   # autoresearch vLLM on :8003
~/bin/gpu-mode-swap.sh prod --json            # production serving (prod-vllm, translate, vision)
~/bin/gpu-mode-swap.sh free --json            # everything down
```

Always call by **absolute path** (the `gpu-mode` alias doesn't load in
non-interactive shells). Full contract (output modes, exit codes, env config,
sudo, failure modes): [`bin/README.md`](bin/README.md).

## Gotchas

- **Tailscale SSH only** — the DGX is not reachable over the home LAN anymore
  (DHCP dropped it while it stayed up on the tailnet). Reach it by tailnet name
  (`dgx-llm-1`). Telemetry is pulled by the mini over the LAN.
- **Deploy-only checkout** — commit on your workstation, push, then `git pull` on
  the DGX. Never leave an unpushed commit on the DGX ([`AGENTS.md`](AGENTS.md)).
- **Health = TCP-open, not HTTP** — inference servers stop answering HTTP
  `/health` under load while still serving; a closed port is the real "down."

## Related

- Telemetry collector: [dgx-scrape](../dgx-scrape/README.md)
- GPU dashboards: `../observability/backend/grafana/dashboards/Homelab/` (GPU —
  DCGM, DGX — Services)
- Systems index: [`infra/README.md`](../README.md)

## NVIDIA's DGX Spark skill

The DGX is a DGX Spark Founders Edition (GB10). NVIDIA's `dgx-spark-skills` (identification, known issues, updates,
recovery, Field Diagnostics, support evidence) is copied into
[`workstation/claude/skills/dgx-spark-skills/`](../../workstation/claude/skills/dgx-spark-skills/SOURCE.md); its
`SOURCE.md` shows how to run its helpers against this box from the X3.

## GPU memory per process

The GB10 is unified memory, so DCGM cannot report framebuffer use and `nvidia-smi` shows N/A
for device memory. [`bin/gpu-process-metrics.sh`](bin/gpu-process-metrics.sh) (systemd
`gpu-process-metrics.timer`, every 30 s) reads `nvidia-smi --query-compute-apps`, maps each
PID to its container, and pushes `dgx_gpu_process_memory_bytes{container,process}` to
VictoriaMetrics: the only source for "which service is using the GPU" on this box.
