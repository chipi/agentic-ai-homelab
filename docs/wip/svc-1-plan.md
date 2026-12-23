# svc-1: what moves there from the Mac mini

**Status:** proposal for discussion (2026-12-23). Once the operator decides, it becomes the ADR for the two
OptiPlex boxes, as planned in step 4 of [optiplex-rollout](optiplex-rollout.md). Nothing moves before that ADR,
the box's install and the prerequisites below.

## Why

- **The mini is short of memory.** It has 32 GB, and its Docker VM (colima) gets 20 GB of that.
  - In the 30 days to 2026-12-07, memory use was 77% in the busiest 5% of the time and 91% at peak. Swap was
    2.5 GB at the median and 12.3 GB at peak.
  - Its 61 containers use 8.9 GB today.
- **`svc-1` has room.** It's a Dell OptiPlex Micro 7010 with 64 GB DDR4 and a 512 GB NVMe, running Ubuntu.
  - Docker runs natively there, with no VM to size.
  - The mini then keeps only what has to stay near the house.

## The mini today (inventory, 2026-12-23)

Memory is from `docker stats` on the mini's production engine, read only. Data is the size of each project's
Docker volumes.

| Project | What it is | Memory | Data | Proposal |
|---|---|---|---|---|
| `backend` | VictoriaMetrics, VictoriaLogs, VictoriaTraces, Grafana | 1.9 GB | 12.3 GB | wave 3 |
| `langfuse` | LLM tracing: web, worker, ClickHouse, MinIO, Postgres, Redis | 2.0 GB | 10.1 GB | wave 2 |
| `litellm` | the LLM gateway every agent calls, with its Postgres | 1.2 GB | 0.9 GB | wave 3 |
| `glitchtip` | error tracking: web, worker, Postgres, Redis | 0.6 GB | 1.8 GB | wave 2 |
| `umami` | web analytics, with its Postgres | 0.3 GB | 0.5 GB | wave 2 |
| `n8n` | workflows, with its Postgres and an egress proxy | 0.5 GB | 0.1 GB | wave 2 |
| `*-evals` (bakeoff, fleet, podcast, robotics) | eval catalogs and their MCP servers | 0.6 GB | 4.0 GB | wave 1 |
| `searxng` | web search for agents | 0.1 GB | — | wave 1 |
| `translation-service` | the translation MCP's front end (models on the DGX) | 0.1 GB | — | wave 1 |
| `second-brain` | `sb-mcp` | 0.02 GB | 0.4 GB | wave 1 |
| `homelab-home`, `evals-compare` | the hub page, the eval comparison page | 0.1 GB | — | wave 1 |
| `home-automation` | Home Assistant, Mosquitto, the UniFi poller | 0.4 GB | 1.6 GB | stays |
| `reverse-proxy` | Caddy with Tailscale: the `*.ts.net` names for most services | 0.3 GB | — | stays for now |
| `flotilla` | the fleet daemon, workers, egress proxies | 0.2 GB | 1.2 GB | stays (flotilla's call) |
| `delivery` | Close Listening's email and Web Push (chipi/infra) | 0.1 GB | — | stays (infra's call) |
| `homelab` | the mini's Alloy collector | 0.4 GB | — | stays (one per host) |

**Waiting tenant (not on the mini):** Outpost (`chipi/outpost`, formerly robotics-lab): Mission Control and the
Observatory, now on the X3's `default` engine. It was promised a home on the new boxes (2026-12-20). Wave 1.

## Waves

Each move gets its own window, with a backup first and a rollback: the old stack stays stopped on the mini, with its
volumes intact, until the new one has run for a week.

1. **Wave 1: stateless or small, to prove the box.**
   - Outpost, searxng, translation-service, the eval catalogs, `sb-mcp`, the hub page, `evals-compare`.
   - If one breaks, nothing else depends on it, and its data copies in minutes.
   - This wave also proves routing, backups and monitoring on `svc-1`.
2. **Wave 2: stateful services that only the operator and the agents use.**
   - Langfuse, GlitchTip, umami, n8n: the most memory and data after the backend.
   - Each is a Postgres dump and restore, or a volume copy for ClickHouse and MinIO, plus changing its URL in
     Caddy.
   - Each is down for its own copy window.
3. **Wave 3: the core, each on its own decision.**
   - **LiteLLM:** every agent and service calls it. A move changes `127.0.0.1:4001` for every client on the mini.
   - **The observability backend:** today it runs on the mini, the host it watches most. On `svc-1` it would watch
     the mini from outside; the mini's alert for "the backend is down" then needs a second home.

**What stays on the mini:**
- Home Assistant, which is next to the house's devices.
- Caddy, until routing is decided (below).
- flotilla and delivery, whose owners decide.
- The mini's own collector.

After wave 3, the mini's Docker VM can shrink from 20 GB, which ends its swapping.

## Prerequisites (before wave 1)

- **Install:** Ubuntu and `infra/optiplex/bootstrap.sh svc-1`: Docker, the deploy checkout, Alloy, SSH by key
  only. This is the session where the operator needs help.
- **Power:** check its adapter with the same speed loop as ci-1. A barrel converter caps the CPU at 800 MHz. Then
  confirm 64 GB in the BIOS.
- **Backups:** a restic sub-account for `svc-1` per [ADR-0014](../adr/ADR-0014-homelab-backups-storage-box.md),
  with one restore tested before the first stateful move (wave 2).
- **Routing:** either Caddy on the mini proxies to `svc-1` over the tailnet (nothing changes for clients), or
  `svc-1` gets its own Caddy. Recommended: proxy from the mini first, decide later.
- **UPS:** the rollout note makes a line-interactive UPS with NUT on `svc-1` a requirement before the first
  production service moves. Wave 1 can go without it; waves 2 and 3 can't.
- **Monitoring:** Alloy on `svc-1`, and its alerts (`optiplex-host-stale` and the storage errors) already cover
  `box="svc-1"`.

## Open for the operator

1. **The split:** is the table's split right (waves 1-3, and what stays)?
2. **The core:** does wave 3 happen at all, or do LiteLLM and the observability backend stay on the mini for good?
3. **Routing:** proxy from the mini's Caddy, or a Caddy on `svc-1`?
4. **The UPS:** the model and the date. That date sets when wave 2 can start.
5. **Other owners:** flotilla, delivery (infra) and Outpost (robotics lab) each confirm their own part.
