# GPU mode-swap — toggle coder-LLM vs autoresearch-LLM on a single GPU

**Date:** 2026-06-12 (v0.1 inline template) → 2026-06-13 (v0.2 promoted to repo) → 2026-09-13 (modes expanded: `prod` / `ollama` / `judging`)
**Status:** v0.2 — script lives at [`infra/dgx/bin/gpu-mode-swap.sh`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/gpu-mode-swap.sh); config via env vars (no fill-in required)
**Reach:** runs on DGX directly (no remote invocation)

A single DGX-class GPU can't host the coder-next vLLM and the autoresearch
vLLM at the same time — both want ~90% of VRAM in their respective profiles.
This recipe is the toggle: one command swaps which one is up, or brings
both down for free / ML training / batch jobs.

The script is version-controlled in the repo and reads its config from env
vars with sensible defaults. The legend below documents the defaults —
override any of them via env vars or `~/.config/gpu-mode.env`, see
[`infra/dgx/bin/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/README.md).

> **Default config (env-var overridable).**
>
> | Knob | Default | Env var |
> |---|---|---|
> | Coder compose dir | `<repo>/infra/vllm/coder-next` | `GPU_MODE_CODER_DIR` |
> | Research compose dir | `~/chipi-infra/infra/ai/vllm/autoresearch` | `GPU_MODE_RESEARCH_DIR` |
> | Prod / translate compose dirs | `~/chipi-infra/infra/ai/vllm/{prod-vllm,translate}` | `GPU_MODE_PRODVLLM_DIR`, `GPU_MODE_TRANSLATE_DIR` |
> | llama-vision compose dir / port | `<repo>/infra/vllm/vision` / `8006` | `GPU_MODE_VISION_DIR`, `GPU_MODE_VISION_PORT` |
> | Coder vLLM port | `9000` | `GPU_MODE_CODER_PORT` |
> | Research vLLM port | `8003` | `GPU_MODE_RESEARCH_PORT` |
> | Coder service name | `vllm-coder-next` | `GPU_MODE_CODER_SVC` |
> | Research service name | `vllm-autoresearch` | `GPU_MODE_RESEARCH_SVC` |
> | Docker command | `sudo docker` | `GPU_MODE_DOCKER` |
> | Privilege prefix (host cmds) | `sudo` | `GPU_MODE_SUDO` |
> | Start timeout per stack (s) | `600` | `GPU_MODE_START_TIMEOUT` |
> | Expected model ids | prod-vllm `NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4`, translate `google/translategemma-12b-it` | `GPU_MODE_PRODVLLM_MODEL`, `GPU_MODE_TRANSLATE_MODEL` |
> | Swap logs + lock | `~/.local/state/gpu-mode/` | `GPU_MODE_STATE_DIR` |

---

## Why this exists

Both vLLM composes are configured to claim most of GPU memory:

- `coder-next` runs with `--gpu-memory-utilization 0.75` on `<coder-port>` (GB10 unified-memory default; overridable via `VLLM_GPU_MEM_UTIL`)
- `autoresearch` runs with `--gpu-memory-utilization 0.60` on `<research-port>`

Running them together either fails OOM at startup or thrashes — they're
mutex by design. Plus Ollama (`:11434`) takes a slice when actively
serving. The mode-swap is the explicit, scriptable contract for which
workload owns the GPU right now.

Modes (only one vLLM owns the GPU at a time):

| Mode | What's up | When |
|---|---|---|
| `code` | coder-next vLLM (:9000) | Day-to-day opencode / Claude Code work with local model |
| `research-vllm` | autoresearch vLLM (:8003), translate stopped | podcast_scraper eval / sweep harness |
| `research-ollama` | no vLLM; Ollama, any model, translate stopped | research and eval runs, incl. the ~90 GiB models |
| `prod` | prod serving vLLM (:8003, 64k), translate (:8005), llama-vision (:8006, gemma4:12b image reader; prod only, 2026-12-07) | production serving — an identical EMPTY drop-in for autoresearch |
| `ollama` | no vLLM; Ollama warm (podcast pipeline) | pipeline runtime — whisper/pyannote/moss + the pinned summary model |
| `judging {a\|b\|n\|x}` | one judge vLLM (:8003) | multi-judge sweep phases (a / b / qwen-next / nemotron) |
| `robotics` | no vLLM, Ollama stopped; the Microduck training container (`robotics-train`) | robot policy training: [robotics-training.md](robotics-training.md) |
| `free` | neither | manual `nvidia-smi`-watching, freeing the box (a training job takes `robotics`, so `status` shows who owns the GPU) |

---

## Quick reference

```bash
gpu-mode                       # → show current state
gpu-mode code                  # → switch to coder-next
gpu-mode research-vllm         # → switch to autoresearch (translate stopped)
gpu-mode research-ollama       # → Ollama only, room for the large models (translate stopped)
gpu-mode prod                  # → switch to the prod serving vLLM (:8003, 64k)
gpu-mode ollama                # → no vLLM; Ollama warm for the podcast pipeline
gpu-mode robotics              # → every vLLM and Ollama down; the Microduck training container up
gpu-mode free                  # → bring all vLLM down
gpu-mode status                # → same as no-arg
gpu-mode status --mode-only    # → just "code" / "research-vllm" / "prod" / "ollama" / "free" (agent-friendly)
gpu-mode code --json           # → switch + machine-readable result on stdout
```

Or if you didn't install the alias (agents: always use this form):

```bash
~/bin/gpu-mode-swap.sh code
```

---

## The script

The script lives in the repo at
[`infra/dgx/bin/gpu-mode-swap.sh`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/gpu-mode-swap.sh).
Versioned, agent-friendly (supports `--json`, `--mode-only`, `--no-color`,
auto-disables color for non-TTY), env-var configurable (no placeholders
to fill in for the default homelab layout).

Co-located reference (install, agent contract, exit codes, output modes,
sudo expectation, env vars, common failure modes):
[`infra/dgx/bin/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/README.md).

### Shell wrapper (optional, in `~/.zshrc`)

```bash
alias gpu-mode='~/bin/gpu-mode-swap.sh'
```

Then `gpu-mode code` ⏎ from anywhere on the DGX.

---

## Install

```bash
# Symlink the repo script into ~/bin so `git pull` ships updates:
mkdir -p ~/bin
ln -sf ~/agentic-ai-homelab/infra/dgx/bin/gpu-mode-swap.sh ~/bin/gpu-mode-swap.sh
echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc   # if ~/bin isn't on PATH already
echo 'alias gpu-mode="~/bin/gpu-mode-swap.sh"' >> ~/.zshrc
source ~/.zshrc
```

Defaults assume your repo clone is at `~/agentic-ai-homelab/` and
podcast_scraper at `~/Projects/podcast_scraper/`. Override paths via
`~/.config/gpu-mode.env` if your layout differs — see
[`infra/dgx/bin/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/README.md).

Verify:

```bash
gpu-mode status
```

Should print current mode + GPU memory used.

---

## Verification (first runs)

The script checks the end state itself and exits non-zero if it isn't reached (prod:
`:8003` and `:8005` both serving their models, `:8006` llama-vision answering `/health`). To read the outcome afterwards:
`sudo -u ops tail -1 /home/ops/.local/state/gpu-mode/last.log`.

By hand, after each transition, three things should be true:

1. **The intended port is listening.** `ss -lnt | grep :<port>`
2. **The "other" port is NOT listening.** Otherwise mode-swap silently
   failed to bring down the prior mode.
3. **GPU memory used dropped** (after `down`) then rose (after `up`).
   If it stays high after `down`, a zombie process is holding VRAM —
   see troubleshooting.

```bash
gpu-mode code
sleep 5
ss -lntH | grep -E ":(<coder-port>|<research-port>)\b"  # only coder-port should appear
nvidia-smi --query-gpu=memory.used --format=csv,noheader
```

---

## Troubleshooting

### A swap ends `MODE=<mode> FAILED: … not serving`

Every swap runs detached and logs to `~/.local/state/gpu-mode/` (as `ops` on the DGX);
`last.log` is the newest, and its last line says how it ended. "Not serving" means that
within `GPU_MODE_START_TIMEOUT` (600 s) `/health` never returned 200 or `/v1/models` never
listed the expected id. Cold loads measured on 2026-10-30: translate up to ~400 s,
prod-vllm ~321 s. Once the cause is fixed, re-run the same mode: it starts only what is
missing.

If it's not first-run: check `cd <compose-dir> && sudo docker compose logs --tail=200`
— most failures are `HF_TOKEN` missing or model revision mismatch.

### Both listening (`BROKEN-BOTH`)

Manual mistake — someone brought one up without the script. The script
handles this by bringing both down then starting the requested one.

### GPU memory still high after `free`

Zombie process holding VRAM. The dashboard's `nvitop` pane will show it.
Common culprits:

```bash
# Find what's still on the GPU:
nvidia-smi --query-compute-apps=pid,used_memory,process_name --format=csv,noheader

# Kill orphan vLLM workers (after compose down):
pkill -9 -f vllm
sleep 2
nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits
```

### Compose `down` succeeds but port still listening

Container is gone but kernel hasn't reclaimed the socket. Usually
self-clears within ~10s; if persistent, something else (host process,
another container) is bound to that port.

---

## Lessons (2026-12-08)

From the eval checkpoint windows (2026-12-08 22:07Z to 2026-12-09 15:03Z): four eval arms and homelab's
AWQ fp8-KV check ran on prod-vllm (:8003) through `/tmp` compose overrides, each swap agreed with infra and
prod and approved by the operator.

- **Memory in `prod` mode is not a leak.** About 14 GiB `MemAvailable` plus ~19 GiB of reclaimable page cache
  (model files already copied to GPU memory); ~9.6 GiB is the driver's own allocations. Vision (~10 GiB fixed:
  one slot, 4k context, no mmap) starts last, after a page-cache drop; its failure only warns.
- **Restore from the base compose,** then remove the overrides. The 2026-12-09 15:03Z restore left the
  deploy checkout clean (`git status --short`: 0 lines).
- **Translate is down for the whole override window** (10:26:55Z to ~15:00Z for the Qwen FP8 arm). Say so
  to prod before the swap.
- **A boot report is the observed log lines,** `/health` and `/v1/models`, verbatim with timestamps. One was
  sent before the boot had run; the times were wrong and had to be corrected.
- **Do not truncate boot-log lines in a swap script.** `cut -c1-220` dropped `quantization` and
  `kv_cache_dtype` on a first boot; read them back from the container log.
- **Before a question that may wait overnight, put a watcher on the peer's log.** A 1.5 h gap before one
  swap came from the session blocked on a question while "N ended" messages sat queued.
- **Stop a restore by named PIDs,** not `pgrep -f` patterns: the match caught the session's own ssh shell
  (process-hygiene).
- **Speed is not comparable across arms on default MoE config.** Qwen FP8 ran on vLLM's default MoE config
  for GB10 (no tuned file).
- **The DGX Ollama has `OLLAMA_CONTEXT_LENGTH=32768`** (the X3 had 65536); note it when comparing runs.

## Future improvements (not done)

- ~~**Healthcheck-aware wait**~~ — **done**: `do_swap` polls `/health` (not
  just port-listening) before declaring a mode ready.
- ~~**Mode = `ollama-only`**~~ — **done**: shipped as the `ollama` mode (no
  vLLM; warms Ollama for the podcast pipeline).
- **Pre-warmed swap** — keep the *idle* compose's image layers warm via
  `docker compose pull` on a cron, so `up` doesn't pay download cost.
- **Auto-idle hook** — systemd timer that runs `gpu-mode free` if no
  client has hit any vLLM for N minutes (frees GPU for opportunistic
  Ollama use).
- **observability metric** — push current-mode as a custom Grafana label
  so dashboards can show "what owned the GPU at time T".

---

## Quick reference card

```
gpu-mode               # show status
gpu-mode code          # coder-next vLLM up (:9000), others down
gpu-mode research-vllm   # autoresearch vLLM up (:8003), others and translate down
gpu-mode research-ollama # Ollama only (no vLLM, no translate), room for the large models
gpu-mode prod          # prod serving vLLM up (:8003, 64k), others down
gpu-mode ollama        # no vLLM; Ollama warm (podcast pipeline)
gpu-mode free          # all vLLM down

Verify port:           ss -lnt | grep :<port>
Verify GPU process:    nvidia-smi --query-compute-apps=pid,used_memory,process_name --format=csv,noheader
Kill zombie vLLM:      pkill -9 -f vllm
```
