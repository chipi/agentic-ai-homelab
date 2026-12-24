# ADR-0016 — svc-1 takes services off the Mac mini, in three waves

**Status:** Accepted (2026-12-23, operator: "Plan looks good"). The open questions were decided the same day
(operator): wave 3 moves, no UPS, Caddy moves after wave 3, and flotilla and delivery are asked to move.
**Amended 2026-12-23** (wave 1 as moved): three of wave 1's services are tied to others by Docker network and move
later (below); the tailnet grants are chipi/infra#178.
**Amended 2026-12-24** (wave 2 as moved; wave 3 planned): Langfuse, GlitchTip, umami, n8n, second-brain and flotilla are on `svc-1`;
`podcast-evals` moved too (below).
**Date:** 2026-12-23

## Context

- **The two boxes.** The two Dell OptiPlex Micro 7010s arrived for CI and services
  ([optiplex-rollout](../wip/optiplex-rollout.md)). `ci-1` has run all self-hosted CI since 2026-12-23. `svc-1`
  (64 GB DDR4, 512 GB NVMe, Ubuntu 26.04) was installed the same day and runs no services yet.
- **The mini is short of memory.** It has 32 GB; its Docker VM gets 20 GB of that, and its 61 containers use
  8.9 GB.
  - In the 30 days to 2026-12-07, memory use was 77% in the busiest 5% of the time and 91% at peak.
  - Swap peaked at 12.3 GB.
- **The inventory.** The service-by-service table (memory, data, owner) is in
  [svc-1-plan](../wip/svc-1-plan.md).

## Decision

- **Wave 1, to prove the box:**
  - Outpost, the waiting tenant from the X3, whole: its three containers and, natively, `outpost-host`, the gates,
    the referee and the CPU simulators (robotics lab's option A, `chipi/outpost` docs/wip/SVC-1-OPTIONS.md; the
    operator, 2026-12-23: only Outpost leaves the X3, every other X3 stack stays). It moves after a trial on
    `svc-1` (real-time factor and camera rendering without a GPU), by robotics lab, with the operator's go per
    step;
  - searxng, translation-service, the four eval catalogs with their MCP servers, `sb-mcp`, the hub page and
    `evals-compare`.
  - **Moved 2026-12-23:** Outpost, searxng, translation-service (LiteLLM by its tailnet name), and the bakeoff,
    fleet and robotics eval catalogs. Each listens on `svc-1`'s tailnet address in 18000-18099, which only the
    mini's Caddy may reach (`tag:svc-host`); its stopped copy on the mini is the rollback until 2026-12-30.
  - **`podcast-evals`** waited for a harness fix: its catalog had neither built nor rendered since 2026-12-21
    (eval and eval harness). **Moved 2026-12-23:** its catalog builds on `svc-1` since eval-harness `dfec6f13`
    (eval-data `a206cb1`, 22:24Z); Caddy routes it to 18014 and 18015; the mini's copy is stopped.
  - **Moved to later waves**, because they are reached by Docker network and container name:
    - `sb-mcp` moves with flotilla in wave 3; flotilla's reads worker calls `http://sb-mcp:8790/mcp` (flotilla,
      2026-12-23).
    - The hub page moves with the observability backend in wave 3. Its nginx proxies to VictoriaMetrics, VictoriaLogs,
      VictoriaTraces and Grafana by name, and the mini's status jobs write its files.
    - `evals-docs` and `evals-compare` are eval's deploy (`chipi/podcast-scraper-eval-data`, `deploy/homelab`).
      Eval plans their move after its audit; it is not yet scheduled (operator, in eval's session, 2026-12-23).
- **Wave 2:** Langfuse, GlitchTip, umami and n8n.
  - **Amended 2026-12-23 (operator): flotilla and `sb-mcp` move with wave 2**, not wave 3. flotilla's workers reach
    GlitchTip (`glitchtip-web-1:8080`), umami (`umami:3000`), n8n (`n8n:5678`), Langfuse (its egress on
    `langfuse_default`) and `sb-mcp` by container name, so the group moves together and those ties stay on
    `svc-1`'s Docker networks. The group's links back to the mini are LiteLLM and the observability backend, by
    their tailnet names. delivery has no such tie and starts first, in parallel (infra).
  - Each moves by a database dump and restore, or a volume copy, in its own window.
  - **Moved 2026-12-23 and 12-24** (times UTC; the mini's stopped copy is the rollback until 2026-12-30):
    - GlitchTip: since 12-23 21:56, port 18060 (web)
    - Langfuse: since 12-23 23:01, port 18061 (web)
    - umami: since 12-23 23:05, port 18062 (app), 18063 (`umami-db`, for the mini's Grafana datasource)
    - second-brain (`sb-mcp`): since 12-24 05:48, port 18065 (`sb-mcp-front`)
    - n8n: since 12-24 05:50, port 18064 (`n8n-front`: editor, case 1 MCP paths, `/metrics`)
    - flotilla: since 12-24 about 06:16, port 18050 (`flotilla-front`), TCP 8487 (`flotilla-hosts`)
    - Each stack has a `docker-compose.svc-1.yml` or its own front under `infra/`. Their Docker networks sit in
      fixed subnets (glitchtip 10.230.1.0/24, langfuse 10.230.2.0/24, umami 10.230.3.0/24, `mcp` 192.168.160.0/20,
      n8n's plumbing 192.168.32.0/20). The mini's Caddy proxies glitchtip, langfuse, umami, n8n, second-brain and
      flotilla to those ports.
  - **`svc1-forward`** (`infra/svc1-forward`, on the mini): nginx stream forwards on the default bridge, because the
    mini's Docker has no free subnet. They keep the mini's old ports for callers that use them:
    `0.0.0.0:4000` to Langfuse (prod's LiteLLM uses `LANGFUSE_HOST=http://homelab:4000`), `127.0.0.1:8090` to
    GlitchTip (the mini's LiteLLM `SENTRY_DSN` via `host.docker.internal`, the glitchtip resolve-stale and
    sourcemaps scripts, mini-metrics `service_up` probes) and `127.0.0.1:3001` to umami. They go when those
    callers use the tailnet names (wave 3, when Caddy moves).
  - **n8n and second-brain differ:** n8n-litellm answers as `litellm` on `litellm_clients` and forwards to
    `https://litellm.tail6d0ed4.ts.net`, so flows keep calling `http://litellm:4000/v1`; `litellm_clients` was made
    by hand on `svc-1`. second-brain runs from systemd (`second-brain.service` and `.timer`, Sundays 05:30
    Europe/Amsterdam) and pushes metrics to `https://vm.tail6d0ed4.ts.net`; the mini's launchd job is disabled.
    `sb-bridge` was not running on the mini and did not move.
  - **Langfuse's** redis and postgres exporter scrapes moved to `svc-1`'s collector.
  - Wave 2 starts only after one restic restore from `svc-1` has been tested
    ([ADR-0014](ADR-0014-homelab-backups-storage-box.md)).
  - delivery (chipi/infra) also moves in wave 2, by infra: one sender at a time, and a tailnet tag
    `tag:svc-host` with a grant to prod's outbox port only.
- **Wave 3, the core:** LiteLLM, the observability backend (Victoria* and Grafana) and flotilla move after wave 2
  (flotilla moved to wave 2 on 2026-12-23, above; the hub page moves with the backend).
  - flotilla reaches its dependencies by their Docker networks and container names, so it moves in the same
    window as LiteLLM and the backend (flotilla's recommendation, operator 2026-12-23). Until then it reaches
    wave 2's services on `svc-1` across the tailnet.
  - LiteLLM: every client's `127.0.0.1:4001` on the mini changes to the new address.
  - The observability backend then watches the mini from outside; the alert for "the backend itself is down"
    needs a check that doesn't run on `svc-1`.
  - **Planned 2026-12-24 (operator: "Yes, start the preparation").** Order, each in its own window with a backup
    first and the mini's stopped copy as the rollback:
    1. Preparation, no downtime: `svc-1` compose files on fixed ports and subnets (LiteLLM 18070-18071, the
       backend 18072-18075), the watchdog, a restic restore test. No policy change: at each cutover `svc1-forward`
       takes the mini's old port (4001, 8428, 9428, 10428) on to `svc-1`, so prod's and the DGX's raw callers keep
       working until infra moves them to the tailnet names.
    2. LiteLLM (0.9 GB of Postgres, about 5-10 min for every client). **Moved 2026-12-24:** down 08:28:29-08:30:11Z
       (the volume copied in 81 s), port 18070 (18071 its Postgres). It needed a grant after all: `svc-1` reaches
       the DGX's model ports only since chipi/infra#181. n8n's stand-in proxy is gone; the gateway joins
       `litellm_clients` on `svc-1` itself. The hub's Spend tabs read its database by `docker exec` and are empty
       until the hub moves.
    3. The backend (14.5 GB, ingest, dashboards and alerting down about 10-30 min). **Moved 2026-12-24:** down
       11:13:33-11:35:41Z, ports 18072-18075. The four volumes copied at about 10.6 MB/s (VictoriaMetrics 6.6 GB in
       590 s). The mini's jobs keep `localhost:8428`/`:9428`/`:3000` through `svc1-forward`, the mini's Alloy writes
       to `svc-1` directly, and a Grafana silence covered the gap. Senders retried and resumed by 11:40Z; the
       DGX's Alloy dropped its log batches from the window. delivery moved the same morning (infra).
    4. The hub, its jobs with it (operator): the inputs that stay on the mini are read over the tailnet. **Moved
       2026-12-24:** the page on 18076 since 12:40Z; its jobs in one container, `hub-jobs`, since 12:55Z (the
       operator: like every other service). The folder was tidied at the same time (README layout). The Spend tabs work again (LiteLLM's database
       is local); Home Assistant through its tailnet name.
    5. The mini's port forwards (`svc1-forward`) go once no caller uses them.
    6. Caddy, last. Its tailnet nodes' state is in its config volume (`/config/tsnet-caddy-<name>`), so a copy
       keeps every name's identity, as flotilla-hosts' did. **Done 2026-12-24** (the operator chose a split over a
       route back): `svc-1`'s Caddy serves the 18 names whose backends are on `svc-1` since 14:01:41Z; the mini's
       Caddy keeps homeassistant, evals and compare, by container name, so Home Assistant needs no change. All
       names were down 14:01:40-14:01:42Z; compare's first handshake after it failed while its certificate loaded.
  - **The watchdog (operator, 2026-12-24):** a launchd job on the mini checks VictoriaMetrics, Grafana and
    LiteLLM on `svc-1` every minute and posts to Slack itself after 3 failures; `svc-1`'s Grafana alerts on the
    mini's heartbeat. Each side watches the other. This also closes RFC-0005's open external dead-man: today
    every "it is down" check runs inside the mini's own Grafana.
- **No UPS** (operator, 2026-12-23). This lifts the rollout note's UPS gate. A power cut can lose the last
  writes of wave 2's databases (Postgres, ClickHouse, MinIO); the nightly restic backups and Postgres's own
  crash recovery are what bound that loss.
- **What stays on the mini:** Home Assistant, which stays near the house's devices, and the mini's Alloy collector.
- **Routing:** during waves 1-3, the mini's Caddy proxies to `svc-1` over the tailnet, so clients' URLs don't
  change mid-move. After wave 3, Caddy itself moves to `svc-1`.
- **How each service moves:** in its own window, with a backup first. The old stack stays on the mini, stopped
  with its volumes intact, for a week after the move. That copy is the rollback.

## Wave 2 notes

- **Restart Caddy after a Caddyfile change; do not only reload.** After the GlitchTip route changed, a reload left
  prod's long-lived connections on the old route. Public telemetry ingest for closelistening and orrery returned
  502 from 21:53 to 22:00:40Z on 2026-12-23 (7.5 minutes).
- **The triage outage** ran from about 21:50Z on 12-23 to about 06:20Z on 12-24: the fleets stopped across the moves.
  That is longer than the 3-4 hours estimated, mostly because the homelab session stalled from 23:09 to 05:47Z.
- **Langfuse was down 22:04-23:02Z.** The first copy run hit a time limit on MinIO's 723,053 files and was resumed.
- `gh` (2.46.0) is installed on `svc-1` for marko, logged in as chipi with the operator's browser login (scopes
  repo, workflow, read:org, read:packages, gist), for flotilla's `deploy.sh` CI check.

## Consequences

- **Positive:**
  - The mini gets about 3 GB of container memory back after waves 1-2, and nearly all of its 8.9 GB after wave 3.
  - Its Docker VM can shrink, which ends its swapping.
  - Outpost gets the home it was promised.
- **Negative:**
  - One more host to patch, back up and monitor.
  - Until Caddy moves, a service behind the mini's Caddy depends on two boxes and the tailnet between them.
  - Without a UPS, a power cut can lose the databases' last writes on `svc-1`.
- **Neutral:** owners outside homelab confirm their own services: Outpost (robotics lab), flotilla, and delivery
  (infra).

## Alternatives considered

- **Move everything at once:** that's one long window with no proven box behind it. Rejected.
- **Give the mini more memory:** a Mac mini's memory can't be upgraded.
- **Use the X3:** it's the operator's development machine, and it was freed from CI on the same day.

## Open

- Outpost's trial on `svc-1`, and where its real bricks connect (USB or Bluetooth at `svc-1`, or real runs stay on
  the X3).
- Resolved 2026-12-24: flotilla moved with wave 2's services, so it reaches them on `svc-1`'s Docker networks. n8n
  still serves two of its read servers (docs, tasks) on the `mcp` network.
