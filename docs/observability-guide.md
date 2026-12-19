# Observability guide: every system, one page

One place for the whole picture: for each system, **what it emits, where that lands, how to look at it, what
alerts on it, and what breaks when it is down**. It links to the recipes and to the other repos' docs rather than
repeating them. Written 2026-12-19 from the code and docs of this repo, chipi/infra (branch
`docs/architecture-refresh`, PR #163) and flotilla; where a statement is inferred rather than read, it says so.

An outsider's version of this page (the design without names, addresses or versions) is kept as a private artifact
for the operator; this one has the real names.

## The shape of it

```text
 prod box ─┐                                      ┌─ Grafana (dashboards, 148 alert rules) ─▶ email / Slack
 DGX ──────┤  Alloy per box, pushes over the      │
 X3 ───────┼─ tailnet TLS nodes (vm., vlogs.,  ──▶ Mac mini: VictoriaMetrics · VictoriaLogs · VictoriaTraces
 mini ─────┤  vtraces.)                           │           GlitchTip (errors) · Langfuse (LLM calls) · Umami
 flotilla ─┘  apps: Sentry SDK → GlitchTip        └─ hub page · triage fleet (flotilla) reads alerts + errors
              LLM calls: LiteLLM → Langfuse
```

- **One backend, on the Mac mini.** VictoriaMetrics (6 months), VictoriaLogs (30 days), VictoriaTraces (30 days,
  5 GiB), GlitchTip, Langfuse, Umami and Grafana all run there
  ([`infra/observability/backend/`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/observability/backend),
  [ADR-0005](adr/ADR-0005-langfuse-glitchtip-self-host.md), [ADR-0006](adr/ADR-0006-mac-mini-observability-provisioning.md)).
- **One collector per box.** Grafana Alloy on the prod box, the DGX, the X3 and the mini; each pushes to the mini.
  Remote senders use the tailnet TLS nodes, never the raw ports ([endpoints](recipes/observability-endpoints.md)).
- **Errors and LLM calls take their own paths.** Apps report errors with a Sentry SDK straight to GlitchTip; every
  call through the LiteLLM gateway becomes a Langfuse trace (success and failure callbacks).
- **One naming scheme to join them.** `namespace`/`service`/`environment`/`instance` labels and the join ids
  (`trace_id`, `run_id`, `episode_id`, `request_id`, `user_id`) are in
  [observability-correlation](recipes/observability-correlation.md); the prod component tag is the same string as the
  Sentry tag, metric `job`, log label and trace `service.name`.
- **One alert file.** All 148 rules live in
  [`rules.yaml`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/backend/grafana/provisioning/alerting/rules.yaml)
  in this repo, whichever system they watch.

## Systems at a glance

| System | Emits | Lands | Look | Alerts (examples) | When it is down |
|---|---|---|---|---|---|
| [Prod box](#prod-box) | host + container + app metrics, logs and `emit_event` JSONL, traces, errors, LLM calls | mini, through a buffering Alloy | Grafana "VPS — Podcast" and podcast folders, Close Listening O11Y MCP | `prod-silent`, OOM/swap, Postgres, backups, pipeline, edge 5xx | users are affected; see [prod](#prod-box) |
| [DGX](#dgx) | host, GPU (DCGM + per-process script), vLLM/Ollama/pyannote/MOSS metrics, container + kernel logs | mini (VM, VLogs) | Grafana "DGX services", "GPU DCGM", hub DGX column | `dgx-silent`, `dgx-prod-model-down`, GPU memory, driver OOM | prod's model, translation, vision and MOSS endpoints stop |
| [Mac mini](#mac-mini) | host (node exporter + push script), service health, Postgres exporters, its own container logs | itself (no tailnet hop) | Grafana "Homelab mini", hub mini column | `mini-service-down`, `litellm-gateway-down`, `langfuse-export-down`, disk/inodes/memory, backups | **everything below loses its backend and its alerting** |
| [Flotilla and fleets](#flotilla-and-its-fleets) | `flotilla_*` metrics, JSON logs, OTLP traces, ERROR → GlitchTip, run ledger | mini; ledger in flotilla's own store | flotilla MCP / CLI / UI, Grafana "flotilla" | `flotilla-silent`, `flotilla-routine-stale`, `glitchtip-sync-failing` | triage stops reading alerts and errors; nothing is filed |
| [Hub page](#hub-page) | `hub_slo_*` gauges, a status snapshot log every 5 min, the 07:00 briefing | VM, VLogs; static JSON on the mini | `hub.tail6d0ed4.ts.net` | `hub-status-stale`, `hub-briefing-missing`, `gh-ci-collector-stale` | the one-glance view and the phone briefing stop; data is unaffected |
| [X3 workstation](#x3-workstation) | host + PSI + GPU, assistant container logs, CI runner log, container inventory | mini | Grafana node/CI dashboards | `x3-silent`, `infra-inodes-low`, CI runner rules | dev and CI on the X3 stop; nothing in prod |
| [Dev](#dev) | errors, logs, traces tagged `environment=dev` + `worktree` | the same backends, separate projects/labels | the `o11y-dev` skill | none by design | nothing; dev never pages and never files issues |

## Prod box

**Emits.** Host node-exporter, cAdvisor and the API's `/metrics` (scraped every 60 s), `postgres-exporter`, a
container-metrics unit; container stdout, the journal, the Caddy log and the `emit_event` JSONL files (query and job
logs, per-user listen/playback/account events); OTLP traces; Sentry errors per surface; LiteLLM's Langfuse callbacks
for every model call. A daily `prod_ops_health.sh` (systemd timer, 06:00 UTC, also a GitHub workflow) pushes
`prod_ops_health_*` gauges; each Postgres dump pushes
`closelistening_pg_backup_last_success_timestamp_seconds`, and the weekly restore check its own timestamp. Deploys
write an event to VictoriaLogs and mark the release in GlitchTip.

**Ships.** One Alloy per box (`/opt/vps-observability`, `base.alloy` plus drop-ins `operator`, `player`, `litellm`,
`postgres`, `selfmon`, `traces`, `unscoped`), writing to the per-service tailnet nodes `vm`, `vlogs`, `vtraces`.
Traces go through Alloy's own OTLP receiver so they can be buffered. Buffers (IADR-008, sized for a 12-hour mini
outage): logs retry without limit, metrics keep a 13-hour WAL, traces queue for 12 hours. Errors go straight to
GlitchTip and are **not** buffered (they stay in the app logs). Restarting Alloy while a sink is down loses what it
holds, so `alloy_sinks_reachable.sh` refuses a reload or recreate while any sink is unreachable. Browser errors and
analytics enter through two public vhosts, `telemetry.` (only GlitchTip's ingest paths) and `analytics.` (only Umami's
script and send), which proxy to the mini.

**Look.** Grafana folders "VPS — Podcast", Podcast Operator, Podcast Player, Common (dashboards live in chipi/infra
`config/grafana/dashboards/`, pushed with `make obs-sync`); the daily four are VPS Overview, Podcast App, Edge
Security and Containers. The Close Listening O11Y MCP (`obs_surface`, `obs_investigate`, `obs_events`,
`obs_metrics`, `obs_traces`) and the `o11y-prod` skill. Runbook: chipi/infra
[`docs/guides/OBSERVABILITY_RUNBOOK.md`](https://github.com/chipi/infra/blob/docs/architecture-refresh/docs/guides/OBSERVABILITY_RUNBOOK.md);
design: [`OBSERVABILITY_ARCHITECTURE.md`](https://github.com/chipi/infra/blob/docs/architecture-refresh/docs/guides/OBSERVABILITY_ARCHITECTURE.md)
and [`HOSTING_AND_INFRASTRUCTURE.md` §10](https://github.com/chipi/infra/blob/docs/architecture-refresh/docs/architecture/HOSTING_AND_INFRASTRUCTURE.md).

**Alerts.** Silence and pipeline: `prod-silent` (critical, no samples 10 min), `ingest-logs-prod-dark`, Alloy
dropping or refusing, trace buffer backing up, spans lost. Capacity: container crashlooping (critical), near its
memory limit, the OOM-kill family (`prod-oom-kill-critical`/`-other`/`-unclassified`), swap convergence, one-offs
outside budget. Data: Postgres down (critical), deadlocks, PANIC, locks, idle-in-transaction, too many clients;
backups older than 26 h (Postgres, player and operator appdata, corpus), restore check older than 8 days;
`prod-ops-health-stale` (27 h). App and edge: `app-http-5xx`, `edge-caddy-5xx-burst`, `site-probe-failing`
(critical), `site-cert-expiring`, `glitchtip-unreachable-from-prod`; the podcast pipeline group (ingestion, nightly
start/finish, naming coverage, enrichment). External: Hetzner and Cloudflare status (muted, shown on the hub).

**When it is down.** Users are affected; the alerts above are how it shows. When the *path* to the mini is down
instead: for up to 12 hours logs, metrics and traces are buffered and replayed, errors are only in the app logs,
browser errors and analytics are lost (their vhosts proxy to the mini), and backup-timestamp pushes are missed (the
stale-backup alerts fire late). Past 12 hours data is lost. Alerts about prod are evaluated on the mini, so a mini
outage also silences them (inferred from where Grafana runs).

## DGX

**Emits.** An Alloy compose stack with `dcgm-exporter` and `cadvisor` pushes host metrics, DCGM, cAdvisor, vLLM
(prod model, research), Ollama, pyannote and MOSS metrics, container logs and kernel-only journal lines (the GPU-driver
alert reads those) ([`infra/observability/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/README.md)).
DCGM cannot report per-process memory on the GB10's unified memory, so
[`infra/dgx/bin/gpu-process-metrics.sh`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/bin/gpu-process-metrics.sh)
(30-second timer) pushes `dgx_gpu_process_memory_bytes{container,process}` and friends. From the mini side,
`infra/dgx-scrape/` pushes `dgx_service_up` per service and a container inventory. Generic DGX errors go to GlitchTip
project `dgx`; the podcast ML services (MOSS, pyannote) report to the `podcast` project.

**Look.** Grafana "DGX services", "GPU DCGM", the hub's DGX column; the GPU mode (`~/bin/gpu-mode-swap.sh
--mode-only`: code, research or idle) decides which vLLM is meant to be up
([gpu-mode-swap](recipes/gpu-mode-swap.md), [`infra/dgx/AGENTS.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/dgx/AGENTS.md),
[terminal dashboard](recipes/dgx-terminal-dashboard.md)).

**Alerts.** `dgx-silent` (critical), `dgx-memfree-crit` (critical, under 8 GB free), `dgx-gpu-mem-overcommit` (over
85 GB of the pool), `dgx-gpu-metrics-stale` (no data counts as firing), `dgx-gpu-driver-oom` (NVRM out of memory in
the kernel log), `ingest-logs-dgx-dark`, DGX Alloy dropping logs, and the serving rules: `dgx-prod-model-down`
(vLLM :8003, critical), `dgx-translate-down` (:8005, critical), `dgx-vision-down` (:8006), `dgx-moss-not-ready`.

**When it is down.** Prod's model, translation, vision and MOSS endpoints stop answering (the serving rules fire);
if only its telemetry is dark, `dgx-silent`, `ingest-logs-dgx-dark` and `dgx-gpu-metrics-stale` fire instead.

## Mac mini

**Emits.** Its own Alloy ([`hosts/homelab/`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/observability/hosts/homelab))
scrapes node_exporter (a LaunchDaemon: as a LaunchAgent it died with the login window), the Postgres exporters
(LiteLLM, Langfuse, GlitchTip), Langfuse's Redis, VictoriaTraces itself, delivery, n8n, second-brain, Home Assistant and
the blackbox site probes, and ships the Docker container logs, all to the local sinks with no tailnet hop. cAdvisor
does not work on colima, so [`infra/mini-metrics/push.sh`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/mini-metrics)
pushes CPU, memory, disk, load, CPU temperature, per-container CPU and memory and `service_up` every 20 seconds. The
mini also runs the pollers that turn outside services into metrics: provider status, Hetzner, Cloudflare edge,
PageSpeed, CI (`ci-ops-poller`), LiteLLM key spend.

**The services it hosts, and what each adds.**

- **LiteLLM** (`:4001`): every request is a Langfuse trace; gateway errors go to GlitchTip; call logs are in its
  Postgres, which Grafana reads with a read-only role ([LiteLLM README](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/litellm/README.md)).
- **Langfuse**: projects `agents`, `podcast-dev`, `podcast-prod`. Its keys must match LiteLLM's;
  `infra/langfuse-check/` proves the export works (`langfuse_export_up`).
- **GlitchTip**: every app's errors, `environment` separating dev from prod; `resolve-stale.py` (daily 05:15)
  resolves dev issues after 3 days and others after 14. Project registry: [agent-access](recipes/agent-access.md).
- **Umami**: site analytics, read by Grafana through the `umami-pg` datasource.

**Look.** Grafana "Homelab mini", "LLM gateway", "Logs overview", the hub's mini column. Every UI is a tailnet TLS
node (`grafana.`, `langfuse.`, `glitchtip.`, `umami.`, `litellm.` `/ui/`, `vm.`, `vlogs.`, `vtraces.`, `hub.`, all
`.tail6d0ed4.ts.net`). Agents read through the Grafana MCP (Viewer service account) and the tokens in
[agent-access](recipes/agent-access.md).

**Alerts.** `mini-service-down` (GlitchTip, Langfuse, Umami, VictoriaMetrics: no 200 for 8 min),
`litellm-gateway-down` (critical), `langfuse-export-down` (dead-man for key drift), memory and CPU temperature
(`mini-cpu-temp-crit` critical), the colima port-forward and VM egress rules, `infra-disk-low`/`-crit`,
`infra-inodes-low`, `infra-mem-*`, `infra-oom-kill`, homelab and off-site backup staleness, Docker prune staleness,
`ingest-logs-homelab-dark`, `grafana-alert-rules-drift`, and billing (`billing-openrouter-credit-low`,
`billing-fleet-day-high`).

**When it is down.** This is the one that matters most: the mini is the backend *and* the alert evaluator. Every
other system keeps working, but nothing is stored (beyond the prod box's 12-hour buffer), nobody is alerted, the hub
and the triage fleet go blind, and every LLM call through LiteLLM fails (the gateway is on the mini too). The
blast radius per dependency is in the [dependency map](observability-dependency-map.md); how the stack is built is in
[mac-mini-observability](recipes/mac-mini-observability.md).

## Flotilla and its fleets

**Emits.** flotillad logs JSON to stdout (`service=flotillad`), shipped by Alloy to VictoriaLogs; it pushes
`flotilla_up`, `flotilla_host_check`, `flotilla_routine_last_success_timestamp_seconds`,
`flotilla_routine_freshness_seconds`, `flotilla_spend_day_usd`, `flotilla_cases_open`, run durations and store waits
to VictoriaMetrics; it sends OTLP traces to VictoriaTraces (and passes the endpoint to its workers); ERROR records go
to GlitchTip when a DSN is configured. Every run, decision and filing is in flotilla's own store (the ledger), which is
durable. Workers call models through LiteLLM, each with its own key, so model calls are Langfuse traces and LiteLLM
spend.

**What the triage fleet does with everything else.** Each cycle reads the firing, non-meta Grafana alerts and up to
100 unresolved GlitchTip errors, decides file, dismiss, clean up or escalate (an LLM investigates, through LiteLLM),
files GitHub issues, and mirrors the operator's closes back onto GlitchTip. Dev projects and flotilla's own alerts
(`meta=true`) are never triaged, so the fleet never triages the platform it runs on. A shadow version runs beside the
live one and writes `shadow=true`; shadows never alarm.

**Look.** The flotilla MCP (`status`, `runs_list`, `run_show`, `ledger_query`, `models_calls`, `cases_list`, ...),
the CLI (`docker exec flotillad flotilla runs <routine>`, `flotilla status`, `flotilla pairs`), the UI, Grafana
"flotilla". Docs: flotilla [`docs/operations/triage.md`](https://github.com/chipi/flotilla/blob/main/docs/operations/triage.md),
[`triage-runbook.md`](https://github.com/chipi/flotilla/blob/main/docs/operations/triage-runbook.md),
[`mcp.md`](https://github.com/chipi/flotilla/blob/main/docs/operations/mcp.md),
[`deployment.md`](https://github.com/chipi/flotilla/blob/main/docs/architecture/deployment.md).

**Alerts** (in this repo's rules, `meta=true`): `flotilla-silent` (no `flotilla_up` for 10 min),
`flotilla-host-check-failing`, `flotilla-routine-stale` (last good run older than the routine declares),
`glitchtip-sync-failing`.

**When it is down.** Nothing is scheduled: triage stops, so alerts and errors still reach email and Slack but are no
longer filed or deduplicated; a run in flight ends `interrupted` and never acts. `flotilla-silent` fires within about
10 minutes (it looks the same when only the metrics push is broken).

## Hub page

**What it is.** A static page on the mini (`https://hub.tail6d0ed4.ts.net`, tailnet only), with a column per box
(mini, DGX), service traffic lights, sites, SLOs, hosts, projects, the prod database card, job freshness, restarts and
OOMs, the alert banner, alert noise and CI ([`infra/homelab-home/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/homelab-home/README.md)).

**Data.** The page queries VictoriaMetrics, VictoriaLogs, VictoriaTraces and Grafana through same-origin proxies
(`/vm/`, `/vl/select/`, `/vt/select/`, `/grafana/`), reads firing alerts from Grafana, and reads open
`triage-fleet/actionable` issues from GitHub. Jobs on the mini, under launchd: `status-job.js` every 5 minutes (status,
48-hour timeline, analytics, SLO and alert-noise JSON; a snapshot log line to VictoriaLogs, `job=hub-status`; the
`hub_slo_*` gauges), `hub-ci.js` and `ci-job.js` every 5 minutes, and `briefing-job.js` at 07:00 (an HTML briefing,
the headline to the phone through Home Assistant, its last success in VictoriaMetrics). The hub also publishes an
OpenAPI description of `/status.json` that the assistant uses as a tool.

**Alerts.** `hub-status-stale`, `hub-briefing-missing`, `gh-ci-collector-stale`.

**When it is down.** The one-glance view, the morning briefing and the assistant's status tool stop. No data is lost:
the hub reads, it does not store.

## X3 workstation

**Emits.** A user-level Alloy (`alloy-research`, [`hosts/x3/`](https://github.com/chipi/agentic-ai-homelab/tree/main/infra/observability/hosts/x3))
with host metrics including PSI and the `node_drm_*` GPU series, `assistant-*` container logs, the CI runner sync log
(`job="ci-runner-sync"`) and LibreChat and mcp-grafana metrics; an `x3-host` timer pushes the container inventory and
`service_up{box="x3"}` every minute, `dir-usage` pushes directory sizes hourly ([`infra/x3/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/x3/README.md)).

**Alerts.** `x3-silent`, `x3-host-stale`, `x3-storage-errors`, `x3-gpu-memory-full` (dormant since the GPU failure), `infra-inodes-low` (its `/tmp`
tmpfs ran out of inodes on 2026-12-14), and the CI runner set (`x3-ci-*`, `gh-runner-offline`,
`gh-runner-version-behind`, `gh-job-queued-long`).

**When it is down.** Development and the self-hosted CI runners stop; nothing in prod depends on it.

## Dev

The contract ([o11y-dev](recipes/o11y-dev.md)): errors to GlitchTip project `<project>-dev` with `environment=dev` and a
`worktree` tag; logs to VictoriaLogs and traces to VictoriaTraces with the same labels; metrics optional. Before a PR,
the `o11y-dev` skill prints one line per branch (`O11Y-DEV <project> <branch>: errors=N ...`), or `NOT CHECKED` when a
source cannot be read. No alert rules, by design: a dev error never pages and never becomes a GitHub issue (the triage
fleet skips `-dev` projects), and GlitchTip resolves dev issues after 3 days. The lifecycle is o11y-dev → CI →
deploy-verify / telemetry-probe → o11y-prod.

## Alerting: from a rule to a person

- **Rules**: 148, all in this repo's `rules.yaml`, provisioned into the mini's Grafana; a drift check alerts when the
  loaded rules differ from the file (`grafana-alert-rules-drift`).
- **Routing** ([alerting README](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/backend/grafana/provisioning/alerting/README.md)):
  everything goes to email (grouped for 30 minutes, repeated daily); `severity=critical` also goes to Slack after 30
  seconds, with a mute link. Muted by design: datasource no-data/errors and the watchdog, outside providers'
  incidents (shown on the hub instead), and a few known-noisy rules.
- **Silence is an alert**: pushed metrics are `noDataState: OK` with a dead-man rule beside them (`*-silent`,
  `*-stale`, `*-dark`), so a sender that stops shows up as one clear alert, not a flood of no-data.
- **Triage**: the flotilla triage fleet reads the same firing alerts and files what needs a person.

## Where to go next

- [Endpoints](recipes/observability-endpoints.md): names, ports and the TLS nodes.
- [Correlation](recipes/observability-correlation.md): following one request across all signals.
- [Dependency map](observability-dependency-map.md): what reads what, and the blast radius of each credential.
- [Triage: the first 15 minutes](recipes/homelab-triage-first-15-minutes.md).
- [Dev observability](recipes/o11y-dev.md), [mini provisioning](recipes/mac-mini-observability.md),
  [agent access](recipes/agent-access.md).

## Not covered

- Nothing here was checked against the running systems today; it is a reading of code and docs (2026-12-19).
- chipi/infra is read from the open branch `docs/architecture-refresh`; if PR #163 changes before it merges, the prod
  section may lag. Its own guide says it has drifted and points to the runbook for the current state.
- Alert thresholds are summarised from rule titles and comments; `rules.yaml` is the source.
- The MacBook's collector (`hosts/macbook/`), Home Assistant's household alerts and the websites' own dashboards are
  not described.
