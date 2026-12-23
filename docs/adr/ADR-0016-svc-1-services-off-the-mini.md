# ADR-0016 — svc-1 takes services off the Mac mini, in three waves

**Status:** Accepted (2026-12-23, operator: "Plan looks good"). Wave 3, the UPS and the final routing are still
open (below).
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
  - Outpost, the waiting tenant from the X3;
  - searxng, translation-service, the four eval catalogs with their MCP servers, `sb-mcp`, the hub page and
    `evals-compare`.
- **Wave 2:** Langfuse, GlitchTip, umami and n8n.
  - Each moves by a database dump and restore, or a volume copy, in its own window.
  - Wave 2 starts only after a UPS with NUT is on `svc-1` and one restic restore from `svc-1` has been tested
    ([ADR-0014](ADR-0014-homelab-backups-storage-box.md)).
- **Wave 3, the core:** LiteLLM and the observability backend (Victoria* and Grafana). Not decided: each gets its
  own decision after wave 2.
- **What stays on the mini:**
  - Home Assistant, which stays near the house's devices;
  - the mini's Alloy collector;
  - Caddy, as the front door for now;
  - flotilla and delivery, unless their owners move them.
- **Routing:** first, the mini's Caddy proxies to `svc-1` over the tailnet, so clients' URLs don't change. A Caddy
  of `svc-1`'s own is a later decision.
- **How each service moves:** in its own window, with a backup first. The old stack stays on the mini, stopped
  with its volumes intact, for a week after the move. That copy is the rollback.

## Consequences

- **Positive:**
  - The mini gets about 3 GB of container memory back after waves 1-2, more after wave 3.
  - Its Docker VM can shrink, which ends its swapping.
  - Outpost gets the home it was promised.
- **Negative:**
  - One more host to patch, back up and monitor.
  - A service behind the mini's Caddy now depends on two boxes and the tailnet between them.
- **Neutral:** owners outside homelab confirm their own services: Outpost (robotics lab), flotilla, and delivery
  (infra).

## Alternatives considered

- **Move everything at once:** that's one long window with no proven box behind it. Rejected.
- **Give the mini more memory:** a Mac mini's memory can't be upgraded.
- **Use the X3:** it's the operator's development machine, and it was freed from CI on the same day.

## Open

- Wave 3: whether LiteLLM and the observability backend move at all.
- The UPS: its model and its date.
- Caddy on `svc-1` itself, after wave 2.
