# svc-1: what moves there from the Mac mini

**Status:** accepted as [ADR-0016](../adr/ADR-0016-svc-1-services-off-the-mini.md) (2026-12-23, operator: "Plan
looks good"). This note keeps the inventory and the working detail. Nothing moves before the box's install and
the prerequisites below.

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
| `langfuse` | LLM tracing: web, worker, ClickHouse, MinIO, Postgres, Redis | 2.0 GB | 10.1 GB | wave 2, with flotilla |
| `litellm` | the LLM gateway every agent calls, with its Postgres | 1.2 GB | 0.9 GB | wave 3 |
| `glitchtip` | error tracking: web, worker, Postgres, Redis | 0.6 GB | 1.8 GB | wave 2 |
| `umami` | web analytics, with its Postgres | 0.3 GB | 0.5 GB | wave 2 |
| `n8n` | workflows, with its Postgres and an egress proxy | 0.5 GB | 0.1 GB | wave 2 |
| `*-evals` (bakeoff, fleet, podcast, robotics) | eval catalogs and their MCP servers | 0.6 GB | 4.0 GB | wave 1: moved 2026-12-23, except podcast (its catalog is broken since 12-21) |
| `searxng` | web search for agents | 0.1 GB | — | wave 1: moved 2026-12-23 |
| `translation-service` | the translation MCP's front end (models on the DGX) | 0.1 GB | — | wave 1: moved 2026-12-23 |
| `second-brain` | `sb-mcp` | 0.02 GB | 0.4 GB | wave 2, with flotilla (its reads worker calls `sb-mcp` by name) |
| `homelab-home` | the hub page | 0.05 GB | — | wave 3, with the backend (it proxies to it by name) |
| `evals-docs`, `evals-compare` | the eval docs and comparison pages (eval's deploy) | 0.05 GB | — | planned by eval after its audit |
| `home-automation` | Home Assistant, Mosquitto, the UniFi poller | 0.4 GB | 1.6 GB | stays |
| `reverse-proxy` | Caddy with Tailscale: the `*.ts.net` names for most services | 0.3 GB | — | after wave 3 |
| `flotilla` | the fleet daemon, workers, egress proxies | 0.2 GB | 1.2 GB | wave 2 (operator, 2026-12-23): its workers reach GlitchTip, umami, n8n, Langfuse and `sb-mcp` by name (flotilla moves it) |
| `delivery` | Close Listening's email and Web Push (chipi/infra) | 0.1 GB | — | wave 2 (asked, infra moves it) |
| `homelab` | the mini's Alloy collector | 0.4 GB | — | stays (one per host) |

**Waiting tenant (not on the mini):** Outpost (`chipi/outpost`, formerly robotics-lab), whole: the containers
(Observatory, Mission Control, Workshop) and, natively, the host service, the gates, the referee and the CPU
simulators; about 5 GB of data. **Live on `svc-1` since 2026-12-23** (robotics lab, f61b9ddc, smoke 29 PASS) at
`https://svc-1.tail6d0ed4.ts.net:8445` (its own `tailscale serve`). Every other X3 stack stays (operator,
2026-12-23).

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
3. **Wave 3: the core, after wave 2 (operator, 2026-12-23).**
   - **LiteLLM:** every agent and service calls it. A move changes `127.0.0.1:4001` for every client on the mini.
   - **The observability backend:** today it runs on the mini, the host it watches most. On `svc-1` it would watch
     the mini from outside; the mini's alert for "the backend is down" then needs a second home.

**What stays on the mini:** Home Assistant, which is next to the house's devices, and the mini's own collector.
flotilla and delivery are asked to move in wave 2; Caddy moves after wave 3.

After wave 3, the mini's Docker VM can shrink from 20 GB, which ends its swapping.

## Prerequisites (before wave 1)

- **Install: done 2026-12-23.** Ubuntu 26.04.1 and `bootstrap.sh svc-1` (`BOOTSTRAP PASS`); its metrics and
  logs reach the mini.
- **Power: done.** 64 GB in the BIOS, and the speed loop takes 0.75 s, so there's no power cap.
- **Backups: done 2026-12-23.** Sub-account `homelab_svc1` (infra #177), repository 2b0772cd, the password
  age-encrypted in chipi/homelab-backup. `svc1-backup.timer` runs nightly at 04:30 UTC
  (`infra/optiplex/svc1-backup.sh`). The first run: 28,263 files, 5.46 GB. A restore of its SQLite copies passed
  `integrity_check`, and `homelab-backup-stale` sees `host="svc-1"`.
- **Tailnet access: done 2026-12-23.** `svc-1` is `tag:svc-host` (chipi/infra#178, merged on the operator's go):
  the mini's Caddy may reach its ports 18000-18099, `svc-1` may push to the mini's Caddy names (`:443`), and the
  operator's devices keep SSH and `:8445`. A test page on 18050 answered the caddy container after the tag; it had
  timed out before.
- **Routing:** the mini's Caddy proxies to `svc-1` over the tailnet during waves 1-3, and Caddy moves to `svc-1`
  after wave 3.
- **UPS:** none (operator, 2026-12-23); the nightly backups bound what a power cut can lose.
- **Monitoring:** Alloy on `svc-1`, and its alerts (`optiplex-host-stale` and the storage errors) already cover
  `box="svc-1"`.

## Decided (operator, 2026-12-23)

1. **The split:** as in the table.
2. **The core:** LiteLLM and the observability backend move, after wave 2.
3. **Routing:** the mini's Caddy proxies during the moves, then Caddy moves to `svc-1`.
4. **UPS:** none.
5. **Other owners:** flotilla and delivery (infra) are asked to move in wave 2; Outpost (robotics lab) confirms
   its own.
