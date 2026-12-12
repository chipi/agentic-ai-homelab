# Spec: move the remaining fleet and flotilla docs from the homelab to flotilla

**For:** the flotilla session. **From:** the homelab session, 2026-12-12, on the operator's ask ("we have flotilla and
fleet docs in the homelab repo and we should move them into flotilla's repo, as we moved all of translation into its
own repo"). **Close this note** when the move is done: delete it in the same homelab commit and record it in a
homelab history entry (the next number after 0011).

## Goal

Every doc that is *about* flotilla or a fleet lives in chipi/flotilla. The homelab keeps only docs about its own
services (hosts, gateway, keys, observability, n8n), which mention the fleets as consumers, plus one pointer page
(`docs/fleets.md`). The homelab's strict docs build, its `llms.txt` check, and flotilla's `make docs-build`,
`make docs-lint` and `make lint` (which checks `llms.txt`, capped at 30,000 bytes) stay green.

## Precedent

The 2026-11-17 move put homelab's fleet RFCs, ADR-0008, `fleet-architecture.md`, `fleetd-deploy.md` and history
0005 into flotilla's `docs/history/origin/`, and left `docs/fleets.md` in the homelab as a table of where each went.
Translation (2026-12-12) went the same way into chipi/translation-service.

## Move (homelab path → flotilla path suggested; your layout wins)

| Homelab | Lines | What it is | To |
|---|---|---|---|
| `docs/recipes/flotilla-host-agents.md` | 183 | installing and running `flotilla-host` on the X3, the mini and the MacBook | `docs/operations/host-agents.md` (or fold into an existing operations page; flotilla's history 0011 is the same arc) |
| `docs/wip/eval-harness-feedback-fleet.md` | 170 | the fleet session's running log of eval-harness friction (live) | `docs/wip/eval-harness-feedback-fleet.md` |
| `docs/history/0009-fleet-notes-handed-over.md` | 23 | the fleet items split between flotilla and the fleet session | `docs/history/origin/` (as 0005) |
| `docs/history/0010-fleet-wip-notes-closed.md` | 26 | the fleet session's four wip notes reviewed | `docs/history/origin/` |

Copy each file's content as of homelab `main`, fix its relative links for the new place (links back into the
homelab become `https://github.com/chipi/agentic-ai-homelab/blob/main/...`), then delete it from the homelab.

## Homelab side, in the same pass (the homelab's own files)

- `mkdocs.yml`: drop the nav lines for the four files (recipes `flotilla host agents`, wip `eval-harness feedback
  (fleet)`, history `0009`, `0010`).
- `docs/fleets.md`: add the four rows to its table; **fix its existing links**: they point at flotilla's
  `docs/history/homelab/`, which does not exist (GitHub 404, checked 2026-12-12); the folder is
  `docs/history/origin/`. The same broken path is in `docs/rfc/README.md:38-41`, `docs/adr/README.md:53` and
  `docs/history/0006-delivery-comms-platform-arc.md:15`.
- Repoint inbound links (grep `flotilla-host-agents`, `eval-harness-feedback-fleet`, `0009-fleet-notes`,
  `0010-fleet-wip`): `docs/recipes/x3-deploy.md:19`, `infra/x3/README.md:15`, `docs/wip/README.md:13`,
  `docs/wip/homelab-handover-2026-12-12.md:84,95`, `docs/history/0011-wip-notes-folded.md:9`,
  `docs/history/README.md` if it lists them, `llms.config.json:18`. Then `make llms-txt`.
- `docs/wip/NEXT_STEPS.md` "Fleets" section: already only a pointer; leave it.

## Stays in the homelab (homelab services that fleets use)

`docs/recipes/agent-access.md` (keys, GlitchTip tokens and projects, Langfuse projects: the gateway's and the
services' side), `docs/rfc/RFC-0010-n8n-flows.md` (homelab's n8n; its "boundary with flotilla" section stays),
`docs/observability-dependency-map.md`, `docs/recipes/slack-ops.md`, `docs/recipes/o11y-dev.md`, ADR-0010, ADR-0003,
the RFCs 0008/0009/0011/0012 and ADR-0014 (one or two mentions each). If you find a section in one of these that is
only about flotilla's internals, propose it to the operator rather than cutting it.

## Not in scope (non-doc files; ask the operator before touching)

These are fleet-specific but are config the homelab deploys, not docs: the Grafana dashboards
`infra/observability/backend/grafana/dashboards/Homelab/{bugfix-fleet*,flotilla,signal-fleet-*}.json`, the
workstation skills `fleet-stats` and `triage-fleet-review`, `infra/evh-serve/instances/fleet-evals.env`,
`deploy/hooks/pre-pull.d/10-flotilla-standdown.sh`, `infra/reverse-proxy/flotilla-hosts.serve.json`. List them in
your report with a recommendation each.

## Gates

- Homelab: `make docs-build` (strict, exit 0), `make llms-check`, gitleaks `--exit-code 1` on the staged diff; push
  main; watch CI on the explicit SHA until green.
- Flotilla: `make docs-build`, `make docs-lint`, `make lint` (`llms.txt` under 30,000 bytes: it had 27 bytes to spare
  on 2026-12-12, so give each new file a short `purposes` entry in `llms.config.json` or trim elsewhere).
- The `/work/flotilla/main` checkout holds another session's untracked `web/`, `.impeccable/`, `.claude/`, and its
  branch `fix/remote-follow-trigger` tracks `origin/main`: commit only your paths, push with `git push origin
  HEAD:main` after checking it fast-forwards.
