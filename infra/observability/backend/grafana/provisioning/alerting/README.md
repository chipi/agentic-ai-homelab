# Alerting — provisioned rules, contact points, policies

Grafana alerting rules, notification channels, and routing are defined as code in this directory and loaded into the Grafana instance on the Mac mini on startup. All queries target VictoriaMetrics (infrastructure metrics) or VictoriaLogs (security logs / application events). Changes commit to the repo; `docker compose up -d grafana` reloads provisioning.

## Rules

Rules are grouped by domain. Thresholds are tuned against real baselines observed on 2026-07-20; headroom rationale is noted per rule.

| Rule | Fires when (threshold + for) | Datasource | Intent |
|---|---|---|---|
| **Scrape target down** `infra-target-down` | `up == 0` for 5m | VictoriaMetrics | Critical scrape target lost. Excludes on-demand GPU services (vllm, vllm-autoresearch, vllm-translate, llama-vision, ollama — they swap with gpu-mode-swap). |
| **Host disk low** `infra-disk-low` | Free space < 10% for 10m | VictoriaMetrics | Warning: filesystem usage elevated. Current baselines 33–58% free; 10% is pure headroom. |
| **Host disk critical** `infra-disk-crit` | Free space < 5% for 5m | VictoriaMetrics | Critical: imminent fill risk. Emailed and pushed to Slack #ops-critical. |
| **Host inodes low** `infra-inodes-low` | Free inodes < 10% for 10m, any filesystem with an inode count (tmpfs included) | VictoriaMetrics | Warning: new files fail with ENOSPC while space looks fine. The X3's `/tmp` tmpfs (1,048,576 inodes) ran out on 2026-12-14; 14-day replay: 8 firings, all X3 `/tmp`. |
| **FastAPI 5xx errors elevated** `app-http-5xx` | Rate > 0.01 req/s for 5m | VictoriaMetrics | Application error spike. Covers api, pyannote, moss (all instrumented). Baseline is 0/h; 0.01 req/s ≈ 3+ errors in 5m. |
| **SSH auth failures / probes spiking** `sec-ssh-authfail` | Count > 15 in 5m | VictoriaLogs | Security: SSH probe/auth-failure burst. Prod-podcast is tailnet-only; normal ~0/5m; >15 signals a loop or unexpected exposure. |
| **fail2ban issued a ban** `sec-fail2ban-ban` | Count > 0 (immediately) | VictoriaLogs | Security: confirmed hostile event. Any ban is worth surfacing; fires with no delay. Opens a GlitchTip issue. |
| **Orrery launch data stale** `orrery-launch-data-stale` | No refresh in 7h (for 15m) | VictoriaLogs | Orrery VPS cron (orrerylearn.com) refreshes launch manifest every 6h. Zero successful refreshes in a 7h window means the cron run was missed or the fetch is failing. |
| **Prod ops health check stale** `prod-ops-health-stale` | Last run > 27h ago, or series absent 48h (for 15m) | VictoriaMetrics | Each production app's daily `prod_ops_health.sh` pushes `prod_ops_health_*` gauges; the home page greys to STALE at >26h, this pages at >27h so a dead pusher is reported, not just visible. Generic over `app` labels. |
| **docker-prune stale** `docker-prune-stale` | Last run > 8d ago, or series absent 10d (for 15m) | VictoriaMetrics | Dead-man for the weekly colima disk-reclaim job (`infra/docker-maintenance`). The job was once written-but-never-installed and the disk grew 60G unnoticed — absence of its `homelab_maintenance_last_run_timestamp` push IS the incident. |

## Contact points

Each channel is **pluggable** — its secret is sourced from the backend `.env` (gitignored); leaving it empty silences that channel (alert still fires and is visible in the UI).

- **`default`** (email)  
  Recipient configured in `.env` as `ALERT_EMAIL_TO`. SMTP transport is wired via `GF_SMTP_*` env vars.

- **`critical`** (email + Slack #ops-critical, since 2026-11-01)  
  Every `severity=critical` alert. Both integrations in one contact point, so a critical is emailed AND pushed. Slack goes to the Homelab Ops app's `#ops-critical` incoming webhook, `ALERT_SLACK_WEBHOOK_URL` in `.env`; message `[CRITICAL]` / `[RESOLVED]` + alert + host, the summary, a Grafana link. Design: [`docs/recipes/slack-ops.md`](../../../../../../docs/recipes/slack-ops.md).

- **`slack`** (incoming webhook)  
  Same webhook, plain format `[alertname] [severity]`. No route uses it; kept for ad-hoc tests.

- **`glitchtip`** (webhook → issue ingestion)  
  GlitchTip webhook URL configured in `.env` as `ALERT_GLITCHTIP_WEBHOOK_URL`. Unused since 2026-08-05 (see "No GlitchTip route" below).

## Severity: what may send a message

The operator's rule (2026-12-03): **a message only when the operator has to act and it will not fix
itself.** Everything else is for the UIs (Grafana, the hub). Check a new rule against this before
choosing its severity; a rule without a reason for `critical` is a `warning`.

| Severity | The test | What is sent |
|---|---|---|
| `critical` | Broken right now **and worse every minute you wait**: prod or the DGX dark, Postgres down, the site not answering, a host about to run out of memory or disk, a crashloop | email + Slack #ops-critical within ~30 s, and a resolved message |
| `warning` | Broken and needs the operator, but it waits for a desk: a backup a day late, ingestion stalled, telemetry dark, a failing job | email after **30 min**, only if still firing then; a resolved message later. Anything that clears inside 30 min sends nothing |
| muted (`policies.yaml`) | Not the operator's to act on: an outside provider's status page, a self-healing or self-enforcing event, a warning sign with a rule behind it, an alert that cannot be delivered when it fires (Grafana sends from the mini, so "home internet down" and "VM cannot reach the internet" arrive only afterwards) | nothing; visible in Grafana |

Review of 2026-12-03 (the week to 12-03: 139 firings, about 280 messages with their resolved ones;
78 of the cleared firings lasted under 30 min): 13 rules moved from critical to warning (the four
backups older than 26h, podcast ingestion 36h, homelab and prod logs dark, prod Alloy dropping,
delivery worker down and outbox unreachable, flotilla silent, the mini VM's internet, home internet;
the last two are also muted),
because none gets worse by the minute; 8 rules muted (the list in `policies.yaml`; a 9th, OpenRouter month-to-date spend, the same day); the DGX model
rules stopped firing in robotics mode; the CI runner rule's nightly window covers every runner. The DGX
follows prod's logic: dark, memory and OOM were already critical, and prod's DGX models (vLLM :8003
and :8005) not served are critical too, as the site not answering is, outside robotics mode. The prod-only image reader
(llama-vision :8006, rule `dgx-vision-down`) is a warning, firing only while the GPU mode is prod: vision falls back to the cloud model.

**Noisy rules are reviewed weekly.** A rule that fired 5+ times in 7 days, or cleared by itself
within 30 min 3+ times, is listed in Monday's briefing and on the hub's Levels tab ("Alert noise",
from `infra/homelab-home/src/hub-status.js` `alertNoise`). Each one is fixed at the cause or relaxed here.

## Notification policies

Routing model: **route by severity, not by channel**. The tree stays stable as channels are added/removed; only the receiver reference changes. What `policies.yaml` does today:

- **Root receiver:** `default`, email to `$ALERT_EMAIL_TO`. Grouped by `alertname` and `job`; **group wait 30m** (a warning that clears within 30 min sends nothing), group interval 5m, **repeat every 24h**.
- **Plumbing states** (`DatasourceNoData`, `DatasourceError`, `Watchdog`): muted. They are wiring problems, not incidents; still visible in Grafana and on the hub banner.
- **Good to know** (9 rules by exact title, list in `policies.yaml`): muted, see "Severity" above. The hub shows them on a grey "Good to know (not sent)" line, not the amber bar; its copy of the list (`infra/homelab-home/src/hub-status.js` `MUTED`) is held equal by `test_status.js`.
- **`severity: critical`** → contact point `critical` (email + Slack #ops-critical), group wait 30s. Matched before the meta route, so a critical substrate alert still pushes. Warnings never reach Slack: email only, and the hub's amber bar. (The #ops-daily morning summary is parked, never built: `docs/recipes/slack-ops.md`.)
- **`meta: "true"`** (flotilla's own health, the VM, Grafana's own health; fleetd's rules went with it on 2026-11-16): non-critical ones matched next, email only, never to the triage fleet.
- **No GlitchTip route.** The old `severity=critical → glitchtip` route was removed on 2026-08-05: a matched child route stops the fall-back to the root receiver, so every critical was swallowed, and GlitchTip is a triage-fleet source, so bridging alerts into it would ingest each event twice. The `glitchtip` contact point still exists with a placeholder value; no route uses it.
- **What is critical:** 16 rules since the 2026-12-03 review ("Severity" above). The 2026-11-01 review (30 days of firings) had demoted `infra-target-down` (59 firings, mostly flapping exporters) and `sec-fail2ban-ban` (routine) to warning.

**Who acts on a firing alert.** The triage fleet (flotilla's `triage/cycle` routine, code in [flotilla](https://github.com/chipi/flotilla) `signal-fleet/mvp/`) reads every firing Grafana alert, not a list. When you add a rule:

| You want | You do |
|---|---|
| the fleet triages it | nothing: it is in by default. Give it a stable `alertname`, `service` and `instance` labels, a symptom `summary`, and a probe hint |
| only the operator sees it (substrate) | label `meta: "true"` |
| a new box's issues land in its own repo | add it to `instance_repo_map` in flotilla's triage installation config (read by `signal-fleet/mvp/filing.py` in flotilla; unmapped instances go to this repo) |
| never | let NoData or an absent series impersonate an incident: for pushed metrics use `noDataState: OK` plus a paired dead-man rule; for scraped metrics fix the scrape |

`kind=` is a hint for the triager, never a gate; a new `kind` needs no fleet change.

## Editing

1. Edit the relevant YAML in this directory (`rules.yaml`, `contactpoints.yaml`, or `policies.yaml`).
2. Commit and push.
3. Reload provisioning: `docker compose up -d grafana` in the backend stack directory.
   Gotcha: if the container config didn't change, `up -d` does NOT restart it and the new
   rules are NOT loaded — use the restart-free reload instead:
   `curl -X POST -u "$ADMIN:$PASS" http://localhost:3000/api/admin/provisioning/alerting/reload`

**Rule-authoring gotcha — error-counter series don't exist until the first error.** A rule
querying a label slice that only appears after the first bad event ever (`status="bounced"`,
`outcome="error"`, …) gets NoData on a *healthy* system, and Grafana's default `noDataState`
turns that good news into a permanent `DatasourceNoData` plumbing alert. Set
`noDataState: OK` on such rules. Rules of record: `fleetd-cycle-failing` (2026-08-02, 6 days
false-firing; retired with fleetd 2026-11-16) and `delivery-high-bounce`/`delivery-dead-letter` (2026-08-14→30, 16 days).
The reverse also matters: for dead-man rules watching a series that SHOULD always exist
(`prod-ops-health-stale`, `delivery-scheduler-silent`), absence is the incident —
`noDataState: Alerting` is correct there. Decide which case a new rule is; don't inherit the default.

The strict Grafana provisioning loader validates schema on startup; invalid YAML blocks the container. Check container logs (`docker logs grafana`) if provisioning fails.

Link back to dashboards and observability setup: [../../dashboards/README.md](../../dashboards/README.md) · [../../../README.md](../../../README.md)
