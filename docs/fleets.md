# Fleets: moved to flotilla

The agent fleets (triage, bug fixing, remediation, seo, ops) and their docs live in
[flotilla](https://github.com/chipi/flotilla). The code left this repo between 2026-11-08 and 2026-11-16, and its
docs followed on 2026-11-17 and 2026-12-12 (the operator's decisions). This repo keeps homelab's own operations: the
hosts, the gateway, the keys, observability.

**Where to read about the fleets:** flotilla's docs at <https://chipi.github.io/flotilla/> (the platform, its example
fleets, how each runs), and the installation's own fleets, host configs and runbooks in the private
chipi/flotilla-fleets.

| Was here | Now in |
|---|---|
| `docs/signal-fleet-guide.md` | flotilla [docs/operations/triage.md](https://github.com/chipi/flotilla/blob/main/docs/operations/triage.md) |
| `docs/recipes/signal-fleet-runbook.md` | flotilla [docs/operations/triage-runbook.md](https://github.com/chipi/flotilla/blob/main/docs/operations/triage-runbook.md) |
| `docs/fleet-architecture.md` | flotilla [docs/history/origin/fleet-architecture.md](https://github.com/chipi/flotilla/blob/main/docs/history/origin/fleet-architecture.md) |
| `docs/recipes/fleetd-deploy.md` | flotilla [docs/history/origin/fleetd-deploy.md](https://github.com/chipi/flotilla/blob/main/docs/history/origin/fleetd-deploy.md) |
| RFC-0002, RFC-0003, RFC-0004, RFC-0005 | flotilla [docs/history/origin/](https://github.com/chipi/flotilla/tree/main/docs/history/origin) (same names) |
| ADR-0008 | flotilla [docs/history/origin/](https://github.com/chipi/flotilla/tree/main/docs/history/origin) (same name) |
| `docs/history/0005-bakeoff-matrix-arc.md` | flotilla [docs/history/origin/](https://github.com/chipi/flotilla/tree/main/docs/history/origin) (same name) |
| `docs/history/0009-fleet-notes-handed-over.md`, `0010-fleet-wip-notes-closed.md` (2026-12-12) | flotilla [docs/history/origin/](https://github.com/chipi/flotilla/tree/main/docs/history/origin) (same names) |
| `docs/wip/eval-harness-feedback-fleet.md` (2026-12-12) | flotilla [docs/wip/eval-harness-feedback-fleet.md](https://github.com/chipi/flotilla/blob/main/docs/wip/eval-harness-feedback-fleet.md) |
| `docs/recipes/flotilla-host-agents.md` (2026-12-12) | chipi/flotilla-fleets [docs/host-agents.md](https://github.com/chipi/flotilla-fleets/blob/main/docs/host-agents.md) (private: it names this installation's hosts and paths) |

Their text up to the move is in this repo's git history. The open items:
flotilla's [carry-over backlog](https://github.com/chipi/flotilla/blob/main/docs/wip/homelab-carryover-backlog.md) (moved there 2026-12-12 from the two fleet notes that were here).
