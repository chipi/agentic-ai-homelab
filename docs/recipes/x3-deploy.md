# X3 deploy — the assistant, the collector and the host jobs

!!! warning "2026-12-07: `ollama` and `llama-vision` are stopped and disabled"
    the X3's GPU failed (amdgpu SMU init fails at boot; it boots with `nomodeset` and has no GPU), so `ollama` and `llama-vision` were stopped and disabled. To restore them once the GPU works: `systemctl --user link <the unit file in infra/x3/>` and `systemctl --user enable --now <unit>`. The image reader moved to the DGX (llama-vision, `infra/vllm/vision`, :8006, GPU mode prod only; LiteLLM's `vision` falls back to `vision-cloud` in other modes), and Chat's `assistant` now goes to the DGX prod-vllm, then `assistant-cloud`. The commands below describe the X3 as it was with a working GPU.

## Why this exists

The X3 (`omarchy`) is the third deployment surface next to the mini and the DGX (RFC-0008). Its
services are systemd **user** units, linked from a deploy checkout on `main`, so the dev tree in
`/work/agentic-ai-homelab` can hold branches without changing what runs. Rules:
[`infra/x3/AGENTS.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/AGENTS.md).

## Quick reference

| What | Command (on the X3) |
|---|---|
| deploy a change | `git -C ~/deploy/agentic-ai-homelab pull --ff-only && systemctl --user daemon-reload && systemctl --user restart llama-server alloy-research` (add `ollama llama-vision` once the GPU is back; `x3-host` needs no restart: the timer runs the script fresh each minute) |
| status | `systemctl --user status llama-server alloy-research x3-host.timer dir-usage.timer` (plus `ollama llama-vision` once the GPU is back) |
| flotilla's host agent | a system unit, not ours: `systemctl status flotilla-host`; see [flotilla host agents](https://github.com/chipi/flotilla-fleets/blob/main/docs/host-agents.md) (flotilla-fleets) |
| what is loaded | applies once the GPU is back: `curl -s http://100.92.54.65:11435/api/ps`; llama-server: `curl -s http://100.92.54.65:11436/v1/models` |
| logs | once the GPU is back: `tail -f ~/.local/state/ollama/ollama.log` (not shipped to VictoriaLogs since 2026-12-07; it was `instance:x3 service:ollama`, `service:assistant` before 2026-11-19) |
| a test of a model over ~35 GB | the operator's call (it swaps out the assistant's model; GPU memory rule in `infra/x3/AGENTS.md`) |

## One-time setup

llama.cpp is a release build unpacked under `~/.local/opt`, the way Ollama is. Release v1.1.1 points at
build `b12977`, named in its `nightly-tag.txt`. The Vulkan build needs only the system's Radeon Vulkan
driver, not ROCm. Check the digest against the one GitHub lists for the asset:

```bash
gh release download b12977 -R ggml-org/llama.cpp -p 'llama-b12977-bin-ubuntu-vulkan-x64.tar.gz'
sha256sum llama-b12977-bin-ubuntu-vulkan-x64.tar.gz   # 0c594d3959fc30b3bec61f7a6a488552bc78d97f3793ebd9e96400a4c168381a
mkdir -p ~/.local/opt/llama.cpp-1.1.1 && tar -xzf llama-b12977-bin-ubuntu-vulkan-x64.tar.gz -C ~/.local/opt/llama.cpp-1.1.1 --strip-components=1
~/.local/opt/llama.cpp-1.1.1/llama-server --list-devices   # Vulkan0: AMD Radeon 8060S Graphics (RADV STRIX_HALO)
```

Then the units:

```bash
git clone https://github.com/chipi/agentic-ai-homelab.git ~/deploy/agentic-ai-homelab
D=~/deploy/agentic-ai-homelab
ln -sfn $D/infra/x3/ollama.service ~/.config/systemd/user/ollama.service
ln -sfn $D/infra/x3/llama-server.service ~/.config/systemd/user/llama-server.service
ln -sfn $D/infra/x3/llama-vision.service ~/.config/systemd/user/llama-vision.service
ln -sfn $D/infra/observability/hosts/x3/alloy-research.service ~/.config/systemd/user/alloy-research.service
ln -sfn $D/infra/x3/x3-host.service ~/.config/systemd/user/x3-host.service
ln -sfn $D/infra/x3/x3-host.timer ~/.config/systemd/user/x3-host.timer
ln -sfn $D/infra/x3/dev-engine-prune.service ~/.config/systemd/user/dev-engine-prune.service
ln -sfn $D/infra/x3/dev-engine-prune.timer ~/.config/systemd/user/dev-engine-prune.timer
ln -sfn $D/infra/x3/dir-usage.service ~/.config/systemd/user/dir-usage.service
ln -sfn $D/infra/x3/dir-usage.timer ~/.config/systemd/user/dir-usage.timer
systemctl --user daemon-reload
systemctl --user enable --now ollama llama-server llama-vision x3-host.timer dev-engine-prune.timer dir-usage.timer
systemctl --user restart alloy-research
```

The operator's `sudo` steps (once):

```bash
sudo ufw allow in on tailscale0 to any port 11435 proto tcp comment 'homelab assistant (RFC-0008)'   # the rule's comment predates the rename; the port is ollama's
# 11436 (llama-server) needs no ufw rule: tailscaled (NetfilterMode 2) installs its own input rules for tailscale0, so ufw does not filter tailnet traffic; the mini reached :11436 with no rule (infra, 2026-12-04). The tailnet ACL is the control.
```

The Tailscale ACL (chipi/infra `tailscale/policy.hujson`) lets `tag:homelab-host` reach
`omarchy:11435`, `omarchy:11436` (llama-server) and `omarchy:11437` (llama-vision, 2026-12-04), and nothing else on the X3.

## Verification

The Ollama checks below apply once the GPU is back; until then nothing listens on `:11435`.

- From the mini: `curl -s http://100.92.54.65:11435/api/version` answers; another X3 port does not.
- `curl -s http://100.92.54.65:11435/api/ps` lists `qwen3:30b-a3b-instruct-2507-q4_K_M` with
  `size_vram` equal to its size (on the GPU).
- Nothing listens on `127.0.0.1:11434` (`ss -tln`): the `ollama` unit is the only Ollama.
- The hub: Hosts → X3 lamp green, with service cards for the Assistant eval UIs and the X3 collectors
  (the Ollama card and the `x3-ollama-down` alert went with the GPU, 2026-12-07).
- `x3-host`: `container_uptime_seconds{box="x3"}` and `service_up{box="x3"}` in VictoriaMetrics, and
  `x3_host_last_push_timestamp` under a minute old.
- `dir-usage`: `last_over_time(host_dir_scan_complete{box="x3"}[2h])` is 1 for both roots and
  `host_dir_scan_timestamp` under 70 minutes old (a full pass took ~6 minutes on 2026-12-02). The series
  get one sample an hour, so a plain instant query finds nothing: read them through `last_over_time`.

## Undo

```bash
systemctl --user disable --now ollama llama-server llama-vision x3-host.timer dir-usage.timer
rm ~/.config/systemd/user/ollama.service ~/.config/systemd/user/llama-server.service ~/.config/systemd/user/llama-vision.service ~/.config/systemd/user/x3-host.service ~/.config/systemd/user/x3-host.timer ~/.config/systemd/user/dir-usage.service ~/.config/systemd/user/dir-usage.timer && systemctl --user daemon-reload
sudo ufw delete allow in on tailscale0 to any port 11435 proto tcp
```

Then revert the ACL rule in chipi/infra, and point LiteLLM's `assistant` alias at
`assistant-cloud` only.

## Troubleshooting

- **The unit restarts every 15 s right after boot:** it binds the tailnet address, which exists
  only once `tailscaled` is up; it settles by itself.
- **Slow answers, swap rising:** something else holds GPU memory (GTT 62 GiB), or a request for
  another model swapped the assistant's out. `curl -s http://100.92.54.65:11435/api/ps` shows what is
  loaded; `ss -tlnp | grep ollama` shows whether a second `ollama serve` was started.
- **The assistant's log:** `x3-host.sh` caps it at 50 MB (`X3_ASSISTANT_LOG_CAP_MB`): copied to `ollama.log.1`,
  then truncated in place; the unit appends and the collector follows the truncation. logrotate is not
  installed here.
