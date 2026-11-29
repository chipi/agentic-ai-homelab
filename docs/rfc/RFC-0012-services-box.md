# RFC-0012 — A services box: the production Docker stacks off the Mac mini

**Status:** Proposed (2026-11-29). The operator chose the hardware class the same day; the box is not
bought.
**Relates to:** [ADR-0015](../adr/ADR-0015-x3-github-actions-runners.md) (the plan for three mini PCs:
CI, staging, services; this is the services one),
[RFC-0011](RFC-0011-ci-runner-fleet.md) section B2 (the CI box),
[ADR-0006](../adr/ADR-0006-mac-mini-observability-provisioning.md) (how the mini is provisioned),
[ADR-0009](../adr/ADR-0009-on-demand-dev-docker-engine.md) (the mini's dev engine),
[`infra/mini-engine-setup.sh`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/mini-engine-setup.sh)
(the colima VM the production engine runs in).

## Motivation

The Mac mini (a 2018 Intel Macmini8,1, i7-8700B, 6 cores, 32 GB) runs every production Docker stack of
the homelab, the macOS jobs (the Hub page, collectors, page speed), the agent sessions, and the dev
engine. It is not short of capacity. Over the 7 days to 2026-11-29:

| | Mac mini |
|---|---|
| CPU | 24% on average, 54% in the busiest 5% of 5-minute windows |
| Memory | 64% of 32 GB at the peak, 61% on average |
| Docker | 59 containers, about 9 GB in a 19.5 GB colima VM |
| Disk | 117 GB free, about 7 GB less than 30 days before |
| Heaviest | Langfuse (ClickHouse, web, worker, MinIO), VictoriaMetrics, VictoriaLogs, VictoriaTraces, Caddy, LiteLLM |

The reasons are separation, not load:

1. **One machine fails, everything goes.** Observability, analytics, the model gateway, n8n and the
   agents' host share one seven-year-old box. The observability stack also watches the machine it runs on.
2. **Docker on macOS runs in a VM.** The colima VM caps the engine at 19.5 GB and brings its own network
   faults (the mini's egress probe and `mini_vm_usernet_syn_sent` exist because of them). Linux runs Docker
   natively.
3. **Development shares the box with production.** The dev engine and the agent sessions compete with
   the production stacks for the same 6 cores.

## Proposal

### The machine

- A used tiny PC (no desktop or SFF case, for space and power), not a current-generation one: a 6-core
  CPU is enough (i5-10500T, i5-12500T or Ryzen 5 PRO 5650GE), 16-32 GB as it comes (today's 9 GB fits
  16), a 1 TB NVMe (VictoriaMetrics keeps 6 months; Langfuse's ClickHouse grows). Linux, Docker native.
- Bought after the CI box (RFC-0011 B2), which frees the X3; the mini is not under strain.
- On the tailnet like the mini; the same Alloy and node-exporter collectors as the other hosts.

### What moves, in order

One stack at a time, each with its data, each verified on the Hub before the next. The order puts the
heaviest and most self-contained first:

1. **Observability:** `infra/observability/` (VictoriaMetrics, VictoriaLogs, VictoriaTraces, Grafana,
   Alloy), then `infra/glitchtip/` and `infra/langfuse/`. Every collector that pushes to
   `localhost:8428` on the mini (the `infra/mini-metrics/` loop, `infra/pagespeed/`, the Hub's jobs)
   points at the new host instead.
2. **Public and shared services:** `infra/umami/`, `infra/litellm/`, `infra/n8n/`, then
   `infra/reverse-proxy/` (Caddy) with the public routes it serves.
3. **Containers from other repos** (flotilla's workers, the delivery services, the evals catalogs and
   MCP servers, Home Assistant, unifi-poller): each owning session decides with the operator whether
   theirs moves; Home Assistant may stay.

The mini keeps: the launchd jobs (the Hub page `gen.sh`, `mini-metrics`, page speed), the agent sessions,
the dev engine, and a macOS runner if RFC-0011 phase C ever needs one.

### Per stack

- **Move:** stop the stack on the mini, copy its volumes, start it on the box from the same compose file,
  repoint its clients (Tailscale name, Caddy upstream, collector URLs), check its Hub card and alerts.
- **Rollback:** start the stack on the mini again from its untouched volumes, repoint the clients back.
  The mini's copy is kept until the box's has run a week.
- Every stop on the mini's production engine is a shared-state change: each one needs the operator's go.

## Non-goals

- The staging box (ADR-0015's third machine): not sized here.
- Moving the macOS jobs or the agent sessions.
- High availability: this separates roles, it does not duplicate them.

## Open questions

1. **The box's Docker setup:** rootful Docker from the distribution, or rootless as on the X3 runners.
2. **The Tailscale name** and whether clients address the service or the host.
3. **Backups:** the restic setup covers the mini's volumes (`infra/backup/`); the box needs the same
   before the first stack moves.
4. **Whether Home Assistant moves** (it talks to the local network; a move may change its discovery).

## Alternatives considered

- **Leave everything on the mini.** It has the capacity; it keeps the single point of failure and the VM.
- **One box for CI and services.** CI bursts take all of a tiny box's CPU (RFC-0011 B2) and would slow the
  services in them.
- **A bigger mini (64 GB).** The mini has two slots and 2×16 GB in them; more memory does not address the
  separation or the VM.

## Not covered

- Prices and a specific listing.
- The migration's downtime per stack; it is measured on the first move.
- Whether macOS updates end for the 2018 Intel model; not checked.
