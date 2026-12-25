# ADRs — architecture decision records

Decisions that shape the *structure* of this repo: what's in scope, how
it's organized, what conventions govern it.

Distinct from `docs/history/0002-decisions.md` (operational decisions —
what tool, what port, what tag). The rule of thumb:

- **ADR**: would a future contributor need to know this to make a
  consistent change? → ADR.
- **Decision log**: was this a one-shot choice with a clear context? →
  log entry.

## Format

`ADR-NNNN-short-slug.md`. Numbered sequentially, never renumbered.

Required sections:
- **Status** (Proposed / Accepted / Superseded by ADR-XXXX)
- **Context** — what problem we're solving
- **Decision** — what we're doing
- **Consequences** — positive / negative / neutral
- **Alternatives considered** — what else we looked at, why each was
  rejected
- **References** — cross-links

Keep it short. ADRs that grow past 200 lines usually need to be split.

## When to write one

- Adding a new pillar or sub-pillar.
- Renaming the repo / restructuring directories.
- Picking a license.
- Adopting a new convention that affects multiple files (e.g., "all infra
  composes use env_file pattern X").
- Reversing a prior ADR (write a new one that supersedes it).

## When NOT to write one

- Bug fixes, typos, dependency bumps.
- Choosing a tool/library for ONE concrete use case (decision log instead).
- Anything that affects only a single file's content.

## Index

- [ADR-0001 — Repo scope: four pillars, personal framing](ADR-0001-repo-scope.md)
- [ADR-0002 — Root + per-folder AGENTS.md split](ADR-0002-agents-md-per-folder-split.md)
- [ADR-0003 — Subagent roster: model tiering + advisor/executor escalation](ADR-0003-subagent-roster.md)
- [ADR-0004 — Hardening: inline-by-default; dynamic workflow only for blind-spots](ADR-0004-hardening-workflow.md)
- [ADR-0005 — Self-hosted observability platform: metrics/logs, Langfuse, GlitchTip](ADR-0005-langfuse-glitchtip-self-host.md)
- [ADR-0006 — Mac mini observability host: fresh-start migration + bootstrap/sops provisioning](ADR-0006-mac-mini-observability-provisioning.md)
- [ADR-0007 — Umami self-hosted analytics](ADR-0007-umami-self-host-analytics.md)
- [ADR-0008 — Fleet daemon in Go; framework non-adoption (Temporal/LiteLLM tracks open)](https://github.com/chipi/flotilla/blob/main/docs/history/origin/ADR-0008-fleet-daemon-tech-and-framework-non-adoption.md) — *moved to flotilla 2026-11-17 (its history)*
- [ADR-0009 — An on-demand dev Docker engine on the mini, separate from production](ADR-0009-on-demand-dev-docker-engine.md)
- [ADR-0010 — One telemetry naming contract, set once at the source](ADR-0010-telemetry-naming-contract.md)
- [ADR-0011 — Workstation storage: /work and Docker leave the root rollback domain](ADR-0011-workstation-storage-subvolumes.md)
- [ADR-0012 — tmux workspace persistence: durable topology, ephemeral processes](ADR-0012-tmux-workspace-persistence.md)
- [ADR-0013 — A staging Docker engine on the X3 for robotics-lab, behind its own socket and a sudo-only deploy](ADR-0013-x3-staging-docker-engine.md)
- [ADR-0014 — Homelab backups go to the Hetzner Storage Box, with restic, one sub-account per host](ADR-0014-homelab-backups-storage-box.md)
- [ADR-0015 — The private repos' GitHub Actions run on self-hosted runners, rootless, on the X3 first](ADR-0015-x3-github-actions-runners.md)
- [ADR-0016 — svc-1 takes services off the Mac mini, in three waves](ADR-0016-svc-1-services-off-the-mini.md)
- [ADR-0017 — Three environments: prod, stage and dev](ADR-0017-prod-stage-dev.md)
