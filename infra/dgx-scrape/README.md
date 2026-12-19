# dgx-scrape — DGX service health and container inventory to VictoriaMetrics

A launchd loop **on the mini**. The DGX's own Grafana Alloy ships its host, GPU, container
and app metrics and its logs (see [`../observability/README.md`](../observability/README.md));
this loop adds only what Alloy does not:

1. **TCP health-check** of each DGX service over the tailnet (`dgx-llm-1`) every 20 s →
   `dgx_service_up{service=…}` for the services in `push.sh`'s `SVCS=` (ollama :11434,
   whisper :8000, diarization :8001, moss :8004, cadvisor :8080, dcgm :9400, vllm :8003,
   translate :8005, vision :8006, coder :9000). **TCP-open, not HTTP**: the inference servers
   saturate under load and stop answering HTTP `/health` while still serving (MOSS during
   load tests) — a listening port is the honest "is it up" signal; a crashed service closes
   its port. Two exceptions check HTTP `/health` because a bound port is not enough: `moss`
   (`"status": "ok"`) and `vision` (llama-vision :8006, 200 only once the model is loaded; it
   runs in prod mode only, so the alert is gated on `dgx_gpu_mode`).
2. **Container inventory** of the DGX (one SSH per cycle, mirroring the mini's
   `compose_app_*` metrics), with `docker system df` every 30th inventory (~1 h).

It used to scrape dcgm and cadvisor itself; that stopped when Alloy took over on the DGX
(`push.sh`'s header explains why it would now duplicate data).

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
