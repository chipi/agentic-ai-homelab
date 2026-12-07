# dgx-scrape — DGX telemetry bridge (interim) to VictoriaMetrics

A launchd loop **on the mini** that pulls DGX telemetry into VictoriaMetrics.
Every 20s it:

1. **Scrapes the DGX exporters over the TAILNET** (`dgx-llm-1`) — dcgm (`:9400`,
   GPU) + cadvisor (`:8080`, containers) → VM with `host=dgx`, `instance=dgx-llm-1`.
   Was the LAN IP `192.168.1.111`, repointed to the tailnet name after the DGX
   dropped off the home LAN (DHCP IP changed) while staying up on the tailnet.
   **Requires** the ACL to grant `tag:homelab-host → tag:dgx-llm-host`
   (`chipi/infra` `tailscale/policy.hujson`) — until applied, denied.
2. **TCP health-check** each DGX service → `dgx_service_up{service=…}` for
   ollama/whisper/diarization/openai-whisper/moss/cadvisor/dcgm. **TCP-open, not
   HTTP**: the inference servers saturate under load and stop answering HTTP
   `/health` while still serving (MOSS during load tests) — a listening port is
   the honest "is it up" signal; a crashed service closes its port. Two exceptions
   check HTTP `/health` because a bound port is not enough: `moss` (`"status": "ok"`)
   and `vision` (llama-vision :8006, 200 only once the model is loaded; it runs in
   prod mode only, so the alert is gated on `dgx_gpu_mode`).

## Interim
This is a stopgap. The designed model is a push-collector **on the DGX** itself
(node-exporter + Alloy) shipping to the mini. SSH access is now unblocked — the
DGX push-collector is now **possible** (a pending next step), but currently not
deployed. Until then this LAN pull gives GPU + container metrics + service health,
but **not** DGX host CPU/mem/disk (node-exporter :9100 is down on the box) or
per-container names (cadvisor there exposes only cgroup ids). The DGX also ships
no logs yet.

## Install (run-in-place from the repo)
Handled by [`infra/mini-setup.sh`](../mini-setup.sh) (installs all the launchd
collectors). Or directly — the plist points at `push.sh` **in this checkout**, so
`git pull` ships updates:
```sh
chmod +x push.sh
sudo cp com.homelab.dgx-scrape.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.homelab.dgx-scrape.plist
sudo chmod 644 /Library/LaunchDaemons/com.homelab.dgx-scrape.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.dgx-scrape.plist
```

## Related

- Systems index: [`infra/README.md`](../README.md)
- Global docs: [Pillar 2 — Local AI infra](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/local-ai-infra.md)
- DGX host: [`infra/dgx/README.md`](../dgx/README.md)
