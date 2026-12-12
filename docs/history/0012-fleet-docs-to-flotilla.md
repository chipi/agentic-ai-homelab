# 0012 — the last fleet and flotilla docs moved out

**Date:** 2026-12-12
**Operator:** Marko (chipi)
**Agent:** Claude Opus 5.5, via Claude Code (flotilla session, from the homelab session's spec)
**Outcome:** the operator asked that the flotilla and fleet docs still here move to flotilla, as translation moved
to its own repo. Four files left; the links to flotilla's moved history were fixed; this repo keeps only docs about
its own services, plus [fleets.md](../fleets.md) as the table of where each fleet doc went.

## What moved

| Was here | Now in | Note |
|---|---|---|
| `docs/recipes/flotilla-host-agents.md` | chipi/flotilla-fleets `docs/host-agents.md` (bf9f9fb) | not public flotilla: it names this installation's hosts, tailnet and paths (flotilla AGENTS.md rule 1); flotilla-fleets keeps the host configs it describes |
| `docs/wip/eval-harness-feedback-fleet.md` | flotilla `docs/wip/` (eba7657) | still open; rewrapped to flotilla's 100 columns |
| `docs/history/0009-fleet-notes-handed-over.md` | flotilla `docs/history/origin/` (eba7657) | the record, as written |
| `docs/history/0010-fleet-wip-notes-closed.md` | flotilla `docs/history/origin/` (eba7657) | the record, as written |

Each moved file carries a note naming this repo's commit it came from (e4f3bc1). The spec that asked for the move
(`docs/wip/fleet-docs-move-spec.md`, 88d05f6) is deleted with this entry.

## Links fixed

- Every link to flotilla's `docs/history/homelab/` pointed at a folder that never existed (a 404): the 2026-11-17
  move put those files in `docs/history/origin/`. Fixed in `docs/fleets.md`, `docs/adr/README.md`,
  `docs/rfc/README.md` and history 0006.
- `docs/fleets.md` also linked flotilla's `docs/fleets/README.md`, deleted in flotilla b8f5511 when the
  installation left flotilla's docs; it now points at flotilla's docs site and chipi/flotilla-fleets.
- The host-agents recipe's inbound links (`docs/recipes/x3-deploy.md`, `infra/x3/README.md`, the 2026-12-12
  handover) point at flotilla-fleets. History entries keep their names as written.

## Not moved (config this repo deploys, the operator decides)

| File | Recommendation |
|---|---|
| `infra/observability/backend/grafana/dashboards/Homelab/{bugfix-fleet*,flotilla,signal-fleet-*}.json` | keep: Grafana here provisions them; flotilla could ship a generic dashboard later |
| workstation skills `fleet-stats`, `triage-fleet-review` | keep: they are the workstation's tools for its sessions, not flotilla code |
| `infra/evh-serve/instances/fleet-evals.env` | keep: an instance of this repo's eval-harness serve |
| `deploy/hooks/pre-pull.d/10-flotilla-standdown.sh` | keep: this repo's deploy hook calling flotilla's stand-down |
| `infra/reverse-proxy/flotilla-hosts.serve.json` | keep: the mini's tailnet serve config |
| `infra/observability/backend/grafana/provisioning/alerting/rules.yaml` (the host-check rule's summary names `docs/recipes/flotilla-host-agents.md`) | change the summary to flotilla-fleets `docs/host-agents.md` with the next alert-rule change; not edited here, because a rule change needs a Grafana reload |
