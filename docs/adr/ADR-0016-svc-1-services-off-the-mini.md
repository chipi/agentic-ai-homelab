# ADR-0016 — svc-1 takes services off the Mac mini, in three waves

**Status:** Accepted (2026-12-23, operator: "Plan looks good"). The open questions were decided the same day
(operator): wave 3 moves, no UPS, Caddy moves after wave 3, and flotilla and delivery are asked to move.
**Amended 2026-12-23** (wave 1 as moved): three of wave 1's services are tied to others by Docker network and move
later (below); the tailnet grants are chipi/infra#178.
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
  - **`podcast-evals`** waits for a harness fix: its catalog has neither built nor rendered since 2026-12-21
    (eval and eval harness). It moves when a build passes on `svc-1`.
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
- **No UPS** (operator, 2026-12-23). This lifts the rollout note's UPS gate. A power cut can lose the last
  writes of wave 2's databases (Postgres, ClickHouse, MinIO); the nightly restic backups and Postgres's own
  crash recovery are what bound that loss.
- **What stays on the mini:** Home Assistant, which stays near the house's devices, and the mini's Alloy collector.
- **Routing:** during waves 1-3, the mini's Caddy proxies to `svc-1` over the tailnet, so clients' URLs don't
  change mid-move. After wave 3, Caddy itself moves to `svc-1`.
- **How each service moves:** in its own window, with a backup first. The old stack stays on the mini, stopped
  with its volumes intact, for a week after the move. That copy is the rollback.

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
- How wave 2's services are reached by flotilla across the tailnet until wave 3. n8n is one of them: it serves
  two of flotilla's read servers (docs, tasks) on the `mcp` network (flotilla, 2026-12-23).
