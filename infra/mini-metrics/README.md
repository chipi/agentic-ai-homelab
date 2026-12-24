# mini-metrics — Mac mini host metrics collector to VictoriaMetrics

A launchd loop on the mini that feeds VictoriaMetrics the signals macOS can't
get from a containerized exporter. Every 20s it:

1. (No longer scrapes `node_exporter`. `alloy-homelab` scrapes `:9100` →
   `node_*{instance="homelab",job="node"}`, which the "Homelab — Mac mini"
   dashboard queries; doing it here as well doubled every `node_*` series until
   2026-10-15.)
2. Pushes custom summaries for the start page: `mini_cpu/mem/disk`, `mini_load*`,
   `mini_swap_used_bytes`, `mini_uptime_seconds` (`host=mini`).
3. **Service health** — `service_up{service=…}` for grafana/glitchtip/langfuse/
   umami/victoriametrics (HTTP health checks).
4. **Docker stats** via the docker CLI — `mini_docker_running/total/restarting/
   unhealthy` + per-container `mini_container_cpu_seconds_total{name}` (the cgroup counter, from the Docker API; use `rate()`) /
   `mini_container_mem_bytes{name}` + `compose_app_up/running/total{app,box}`
   (which compose stacks are up).
5. **CPU temperature** (`mini_cpu_temp_celsius`) — the mini runs 24/7, so thermals
   matter. macOS has no `node_hwmon`; read via the SMC (no sudo). See below.
6. **Disk IO** (`mini_disk_io_bytes_per_sec`, `mini_disk_tps`) via `iostat`
   (darwin node_exporter omits `node_disk_*`).

## CPU temperature — `osx-cpu-temp` (GPL, self-provisioning, not vendored)
macOS exposes CPU die temp only via the SMC. `osx-cpu-temp` reads it **without
sudo** on Intel Macs. It's GPL, so it's **not vendored** into this MIT repo.

**Reproducibility (config management):** `push.sh` **builds it itself on first
run** if the binary is missing (`git clone` + `make`, next to the script,
gitignored) — so a fresh machine reinstall gets CPU temp with **no manual step**.
It needs Xcode Command-Line Tools (`git`+`make`) present and one network fetch;
if either is missing it silently skips and the temp metric is just absent. To
force/verify the build manually:
```sh
git clone --depth 1 https://github.com/lavoiesl/osx-cpu-temp /tmp/osx-cpu-temp
make -C /tmp/osx-cpu-temp && cp /tmp/osx-cpu-temp/osx-cpu-temp ./osx-cpu-temp
```
(Apple-Silicon Macs need a different reader; this box is Intel i7-8700B.)

## Install (run-in-place from the repo — no copy-out)
The plist points at `push.sh` **in this repo checkout**
(`…/agentic-ai-homelab/infra/mini-metrics/push.sh`), so a `git pull` ships
script updates with no re-copy.
```sh
chmod +x push.sh
sudo cp com.homelab.mini-metrics.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.homelab.mini-metrics.plist
sudo chmod 644 /Library/LaunchDaemons/com.homelab.mini-metrics.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.mini-metrics.plist
```
The plist hardcodes `/Users/markodragoljevic/...` (operator restore). After
editing `push.sh`, `pkill -f mini-metrics/push.sh` — launchd respawns with the
new script (bash caches the running copy).

## Forward watchdog — `forward-watchdog.sh`

A **second** launchd job (`com.homelab.forward-watchdog`), separate from the 20s
collector: every 30s it proves `docker ps` works, then heart-beats
`mini_forward_up{box="mini"}=1` over the **forwarded** `:8428`. Because the
heartbeat rides the same lima forward, it stops the instant colima's host↔VM
forward breaks on a network transition — and the `mini-forward-down` alert
(`rules.yaml`) fires once fewer than 5 heartbeats land per 10 min, for 10 min
(healthy is 17-20). A rate, not a zero test, because a wedged master still lets a
few probes through. Detect-only; recovery is a human
`colima restart`. Full story + resilience roadmap:
[colima/lima forwarding recovery](../../docs/recipes/colima-lima-forwarding-recovery.md).

```sh
sudo cp com.homelab.forward-watchdog.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.homelab.forward-watchdog.plist
sudo chmod 644 /Library/LaunchDaemons/com.homelab.forward-watchdog.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.forward-watchdog.plist
```

## svc-1 watchdog: `svc1-watchdog.sh`

Grafana's alerts run inside the backend, so they cannot report the backend itself down. Once the backend and LiteLLM
run on `svc-1` (ADR-0016 wave 3), this one-minute job (`com.homelab.svc1-watchdog`) checks their health URLs from
the mini and, after 3 failed checks in a row, posts to Slack itself; it posts again on recovery. It pushes
`homelab_watchdog_last_run_timestamp{box="mini"}`, and `svc-1`'s Grafana alerts when that goes quiet
(`mini-watchdog-stale`), so each side watches the other.

- **Settings:** `~/homelab-watchdog.env` (mode 600, not in git): `SLACK_WEBHOOK_URL`, and optionally
  `WATCHDOG_TARGETS` (`name=url ...`) and `WATCHDOG_VM_URL`. The defaults are `svc-1`'s ports 18070, 18072 and 18075:
  the mini reaches `svc-1`'s 18000-18099 directly, but not its own Caddy names. Until each piece moves, the file
  points that target at the mini's loopback port.
- **Test:** `bash test_svc1_watchdog.sh` (a fake `curl`; it also passes under the mini's bash 3.2).
- **Log:** `~/Library/Logs/svc1-watchdog.log`; the failure counts are in `~/.local/state/homelab-watchdog/`.

```sh
sudo cp com.homelab.svc1-watchdog.plist /Library/LaunchDaemons/
sudo chown root:wheel /Library/LaunchDaemons/com.homelab.svc1-watchdog.plist
sudo chmod 644 /Library/LaunchDaemons/com.homelab.svc1-watchdog.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.svc1-watchdog.plist
```

## OpenRouter spend and vendor credit: `openrouter-spend.sh`

A 10-minute loop (`com.homelab.openrouter-spend`) that pushes OpenRouter's spend and credit (see the script's header)
and, through `vendor-balance.py`, the credit left at the vendors paid directly:
`vendor_balance_amount{vendor,currency,kind}` (`kind="available"` is the headline). Only vendors with a documented
balance API that takes a key we already hold are read (checked 2026-11-29):

| Vendor | Endpoint | Key | Result |
| --- | --- | --- | --- |
| DeepSeek | `GET https://api.deepseek.com/user/balance` ([docs](https://api-docs.deepseek.com/api/get-user-balance)) | the API key | read (`DEEPSEEK_API_KEY_BAKEOFF`, else `DEEPSEEK_API_KEY`, in `infra/litellm/.env`) |
| Kimi (Moonshot) | `GET https://api.moonshot.ai/v1/users/me/balance` ([docs](https://platform.moonshot.ai/docs/api/balance)) | the API key | read (`MOONSHOT_API_KEY_BAKEOFF`, else `MOONSHOT_API_KEY`) |
| Z.ai | none in [docs.z.ai's API reference](https://docs.z.ai/llms.txt) | n/a | not read |
| Alibaba (Qwen) | BSS `QueryAccountBalance` ([schema](https://api.alibabacloud.com/meta/v1/products/BssOpenApi/versions/2017-12-14/apis/QueryAccountBalance/api.json)) | an Alibaba Cloud AccessKey (signed), not the DashScope key | not read; the aliases use a token plan |
| Anthropic, OpenAI | no balance endpoint; usage and cost reports need an Admin key and report spend, not credit | n/a | not direct vendors here |

`python3 infra/mini-metrics/test_vendor_balance.py` tests the parsers on the docs' response shapes. A vendor whose call fails is
skipped, so VictoriaMetrics keeps the last sample (the Hub reads a 2 h window).

The same loop runs `langfuse-latency.py`: Langfuse's metrics API (`GET /api/public/metrics`, Langfuse 3.225)
over the `podcast-prod` project's generations, per model and stage, for the last 24 h, 7 days and 30 days:
`langfuse_generation_calls` and `langfuse_generation_latency_seconds{quantile="0.5|0.95"}` with labels
`project, model, stage, window`. The keys are the project's env file on the mini (`~/podcast-langfuse-prod.env`,
agent-access.md section 8). The `/tokenize` pass-throughs are left out, because they are not model calls.
The Hub's Close Listening page reads it in its "LLM calls" band. `python3 infra/mini-metrics/test_langfuse_latency.py`
tests it on rows shaped like the live API's. `--backfill` prints the samples the loop would have written over each
window's length back (every 10 min, timestamped), so the Hub's "p95 before" works from the first day; run once,
after the first deploy: `python3 langfuse-latency.py --backfill | curl -s --data-binary @- http://localhost:8428/api/v1/import/prometheus`.
A change to either script takes effect when the loop restarts:
`sudo launchctl kickstart -k system/com.homelab.openrouter-spend` (a system LaunchDaemon that runs as `markodragoljevic`).

## Related

- Systems index: [`infra/README.md`](../README.md)
- Global docs: [Pillar 2 — Local AI infra](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/local-ai-infra.md)
