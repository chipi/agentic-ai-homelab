# homelab-home — the hub, the homelab's start page

The tailnet start page at `https://hub.tail6d0ed4.ts.net`: one page over the homelab's machines and services
(hosts, service health, alerts, CI, spend, the fleets, the morning briefing). Every chart and badge links to the
matching Grafana dashboard or service. The page is static HTML that `src/gen.sh` builds; its live numbers come
from the browser (through the page's proxies to VictoriaMetrics, VictoriaLogs, VictoriaTraces and Grafana) and from
the JSON files the jobs write every 5 minutes.

It runs on `svc-1` since 2026-12-24 (ADR-0016 wave 3; before that the Mac mini): two containers, the page's nginx
and `hub-jobs`, from the deploy checkout `/srv/deploy/agentic-ai-homelab/infra/homelab-home`. The mini's Caddy
serves the name, to `svc-1`'s port 18076.

## Layout

| Path | What |
|---|---|
| `README.md` | this file |
| `Dockerfile` | the `hub-jobs` image: `node:22-alpine` and `docker-cli`; the code is bind-mounted, not copied |
| `docker-compose.yml` | the page: `nginx:alpine` serving `www/`, on the backend's network |
| `docker-compose.svc-1.yml` | `svc-1`: the page on 18076, and `hub-jobs` |
| `src/` | the code: `gen.sh` (builds the page), the modules the page inlines (`hub-*.js`), the jobs (`status-job.js`, `ci-job.js`, `briefing-job.js`) and `scheduler.js`, which runs them |
| `config/` | `reminders.json`, `slo-catalogue.json`, the two OpenAPI files the chat UIs read, and `svc-1.env` (the jobs' service addresses on `svc-1`; no secrets) |
| `nginx/` | `default.conf` (the page's proxies) and `40-hub-group.sh` (lets nginx read the page; see Deploy) |
| `test/` | `test_*.js` (run each with `node`) and `fixtures-ci/` (saved GitHub answers for the CI tests) |
| `deploy/mini/` | the mini's three LaunchDaemons, booted out and disabled; the rollback until 2026-12-31 |
| `www/` | generated: the page, the jobs' JSON, the briefings, the CI runs and logs (gitignored) |

## How it runs

- **The page:** nginx serves `www/`. `nginx/default.conf` proxies `/vm/`, `/vl/select/`, `/vt/select/` and
  `/grafana/` to the backend, so the page's own requests need no CORS.
- **The jobs** (`hub-jobs`, `src/scheduler.js`), at the times the mini's launchd ran them:
  - `status-job.js` every 5 minutes: `status.json`, `timeline.json`, `analytics.json`, `slo.json`, and the
    `hub_status_last_success_timestamp` heartbeat that the "Hub status file stale" alert watches;
  - `ci-job.js` every 5 minutes, two minutes later: `ci.json`, `ci-runs/`, `ci-logs/` and the `gh_*` gauges;
  - `briefing-job.js` at 07:00 Amsterdam time: `briefing/<date>.html`, and the headline to the phone through Home
    Assistant.
- **Where the jobs read** (`src/hub-sources.js`; each address has a `HUB_*` override):
  - the backend on `svc-1`'s loopback (8428, 9428, 3000), since `hub-jobs` runs on the host network;
  - GlitchTip, LiteLLM and umami on `svc-1`'s tailnet address, and Home Assistant by its tailnet name
    (`config/svc-1.env`);
  - LiteLLM's and umami's databases through `docker exec`, read-only, so no password leaves those containers;
    hence the docker socket in `hub-jobs`;
  - the secret files in marko's home, mounted read-only (Credentials, below), and flotilla's inbox export
    (`~/signal-fleet/export/inbox.json`).
- **Logs:** `docker logs hub-jobs` (one line per run and each job's own lines); `svc-1`'s Alloy ships them to
  VictoriaLogs like every container's.

## The files in detail
- `src/gen.sh` — regenerates `www/index.html`. Reads service creds from the stack
  `.env` files (`observability/backend`, `glitchtip`, `langfuse`, `umami`) at
  generation time; **contains no secrets itself**. Run it to refresh the static
  shell (the live numbers are fetched client-side).
  - The Hosts tab's **Prod apps** sub-tab (2027-01-01) lists the three prod app boxes (`prod-apps-1` Bathys, `-2` orrery and
    the websites, `-3` fintel; chipi/infra IADR-012), one row each: collector age, load, CPU, memory, root disk, swap,
    containers and uptime, from the box's own node and cAdvisor metrics. The boxes are `HubStatus.APP_BOXES`, so
    `status.json`'s `boxes` and `capacity` carry them too, and the briefing names one that goes silent. The sub-tab's lamp
    is the worst of the three.
    - Under the rows, each box has its service cards: a collectors card (Alloy and cAdvisor), and on `prod-apps-2` the
      Static sites card (`websites-nginx`, moved from prod-podcast on 2027-01-01). No container inventory runs on these
      boxes, so a card's running state and uptime come from cAdvisor: a container it saw in the last 3 minutes is running.
      Bathys's four cards on `prod-apps-1` (site and API with bathys.org's probe, database, feeds worker, telemetry)
      since its prod launch on 2027-01-01; fintel gets cards as it deploys.
  - The Hosts tab's prod service cards add a Database card and freshness on Background jobs.
    - **Database:** connections against max_connections, cache hit over 1 h, size, the longest
      open transaction and deadlocks in 24 h. Red on `pg_up` 0. Amber over 80% of max_connections,
      on a deadlock or on a transaction open over 5 min.
    - **Background jobs:** when the nightly and each digest cadence last succeeded. Amber when the
      nightly is over 26 h, recommendations over 40 d or weekly over 8 d (the same thresholds as
      the alerts).
    - **Every card:** in-place restarts over 7 days (`changes_prometheus` on cadvisor's start
      time; a deploy is a new container and is not counted) and OOM kills over 7 days (on prod,
      `prod_oom_kill` from prod-oom-classify). Amber after a restart in 24 h or an OOM kill in
      the week.
    - **Prod summary row:** the box's OOM kills over 7 days (`node_vmstat_oom_kill`).
    - **"Database statements (24h)":** the apps' top 5 statements by total time, by role and query id;
      the exporter's own (role monitor, most of the time on 2026-11-29) summed on one line.
      The exporter sends no statement text.
- `docker-compose.yml` — `nginx:alpine` serving `www/`, joined to `backend_default`; `svc-1`'s override
  publishes it on 18076 (Layout).
- `nginx/default.conf` — nginx, no auth of its own (tailnet-only since 2026-10-24) + a `/vm/`
  reverse-proxy to `victoriametrics:8428` (same-origin, so the page's JS queries
  VM without CORS), and read-only `/vl/select/` (VictoriaLogs) and `/vt/select/`
  (VictoriaTraces) proxies for the Projects tab. A change to this file needs the
  container restarted: nginx reads it at start.

- `src/hub-status.js` — the hub's status semantics in one place (RFC-0008): what is green, amber or
  red for sites, boxes, Close Listening health, alerts, Needs you, delivery, credit, spend and
  capacity. It returns data; `src/gen.sh` inlines it and the page draws from it. Tests:
  `test/test_status.js` (the module), `test/test_page.js` / `test/test_uptime.js` (the page on top of it).
- `src/hub-slo.js` + `config/slo-catalogue.json` — the service levels (RFC-0009, "As built"): the
  catalogue has one entry per SLI (`id`, `service`, `group`, `sli`, `good_ratio`, `objective`, `link`, optional
  `app` for the Projects band and `note`). `id` (lowercase letters, digits, dashes, unique) is the row's stable name in
  `slo.json` for readers that compare snapshots (flotilla, RFC-0017): keep it when the service or sli text changes. `good_ratio` is a PromQL ratio of good to all with a `[window]`
  placeholder the job fills with `28d`, `7d` and `1d` (`[window:1m]` for a subquery). The module turns a ratio
  into the error budget (`1 - objective` of 28 days), a state (meeting: 25 % of the budget or more left; at risk:
  under 25 %; breached: under 0; stale: no data, or numbers older than 15 minutes), the rows sorted by budget left
  inside each group and 28 daily values for the sparkline, and draws the **Levels** tab (between Sites and Hosts),
  the Overview card ("<meeting> of <all> meeting", red when one is breached) and a "Service levels" band on each
  Projects page (rows with that `app`). A query with no data is stale, never 100 %. Probe SLIs carry the Sites
  tab's egress gate (`mini_vm_egress_ok`: minutes while the mini itself was offline leave the window); the test
  refuses a probe query without it. To add an SLI: add an entry and run it once in VictoriaMetrics (vmui or
  `curl --data-urlencode query=...`, with `[window]` replaced by `28d`); an entry whose query returns nothing
  does not belong in the catalogue. Tests: `test/test_slo.js` (the module and the catalogue file), `test/test_page.js`
  (the page's part).
- `src/hub-project.js` — the Projects tab (`#projects/<app>/<period>/<compare>/<audience>`), one page
  per app: Close Listening, Orrery, Evals, Websites. Bands:
  - usage (Umami, through Grafana's `umami-pg`);
  - delivery (the app's own request metrics in VictoriaMetrics; Close Listening splits app
    requests from its background calls);
  - database (Close Listening: the prod Postgres from postgres-exporter: transactions, rollback
    share, cache hit ratio, statements and their mean time from `pg_stat_statements`, peak
    connections, deadlocks, temp files, size);
  - edge and uptime (Cloudflare's 1 h request counts per host, the mini's probes);
  - jobs (Close Listening: nightly run time from the run container's lifetime in cadvisor,
    episodes and enricher failures from VictoriaLogs through the read-only `/vl/select/` proxy;
    the time per pipeline stage, from the api's histograms, one value per feed per run);
  - assistant tools (Close Listening: the MCP and Obs MCP tool calls, their p95 and the calls over 5 s).

  Bands can carry tables, read over the band's own period:
  - Close Listening Delivery: the slowest routes (per-route histogram; p95 against the comparison;
    the API deploys in the period).
  - Close Listening Database: the slowest SQL by statement text and each route's time in SQL. Both come
    from the APIs' psycopg spans in VictoriaTraces (`/vt/select/`), parameterised text with no values.
    The pool's pre-ping (a bare `;`) is summed under the table.
  - The MCP tools of Close Listening and Evals, and Orrery's routes.

  `#projects/cl-stage` is the same page for Close Listening's stage on `svc-1` (ADR-0017), built by the same
  factory with every query pinned to the stage (`instance="stage-cl"`, `environment:stage` in logs,
  `deployment.environment` `stage` in traces): Delivery, Database, Assistant tools and Jobs. It has no Usage,
  Page speed, Edge and uptime or LLM calls (no Umami, Cloudflare, probes or Langfuse series for the stage yet),
  and its cards carry no link to prod's Grafana panels. The `svc-1` section of the Hosts tab lists the stage's
  five URLs and one lamp per `up{environment="stage"}` scrape job (grey when the job has no series).

  Orrery's Delivery band covers its user routes (/mcp and the OAuth flow) with /ask on its own cards;
  Evals adds MCP p95 and the calls over 10 s. A p95 at or past a histogram's last bucket reads
  "over" that bucket (60 s for the APIs, 10 s for the MCP servers).
  The Overview's Projects table has a Speed column: each app's server p95 over 7 days against the
  7 before (red when 20% slower), and its slowest route with 10 or more calls.

  Each card is the period so far (Today, 7 days, 30 days) against the previous period, the same
  day last week or the average of earlier periods, over the same stretch of time. Each chart draws
  the comparison dashed under the current line. A comparison window that starts before its number
  has data is left out ("no comparison"):
  - older than the source keeps (VictoriaLogs: 30 days);
  - before the Umami event was first seen;
  - before the gauge's first sample.

  "Beta users" leaves out the operator's own Umami sessions (`operatorIds`, the Player's
  `distinct_id`). Apps are entries in `APPS` plus a link in the tab's `#pj_apps` nav. Tests:
  `test/test_project.js`.
- `src/status-job.js` — runs the same module on the mini every 5 minutes (launchd
  `com.homelab.hub-status`), writes `www/status.json` (served at `/status.json`), logs each
  snapshot to VictoriaLogs (`job:hub-status`), and records `hub_status_last_success_timestamp`
  (alert `hub-status-stale`). It also writes `www/timeline.json` (served at `/timeline.json`,
  use case H7, incident write-ups): the last 48 h of alert changes, deploys, backups, drills,
  drift, failed CI runs, new GlitchTip issues and container starts, grouped by kind (`byKind`),
  each kind oldest first, each event one finished `line` (`<local time> — <what> — <ref>`, the
  ref finding it in its source) that the assistant copies; "last night" (19:00 to 07:00) is computed and its events flagged `lastNight`; a source
  that fails is named in `missing`. The assistant does not read this file: it reads one kind at a time,
  `www/timeline/<kind>.json` and `last-night.json` (only the lines), as `getTimeline` (`config/openapi.json`).
  And `www/analytics.json` (served at `/analytics.json`): per Umami site (dev sites left out),
  visitors and pageviews today, yesterday, the last 7 days and the 7 before (local days), and the
  7 days' top pages, referrers, countries and click events, read through Umami's API with the admin
  login in `~/umami/.env` (one login per run, token in memory only). The assistant reads it as
  `getSiteAnalytics`. A run takes ~5 s with 7 sites (2026-11-04).
  And `www/fleet.json` (served at `/fleet.json`, use case H6): what the triage fleet wants from the
  operator. `needsYou` is the fleet's own count (escalations of the last 7 days + bug proposals, as
  `signal-fleet/mvp/inbox.py` in [flotilla](https://github.com/chipi/flotilla) counts them), each escalation with its filed issue, plus every escalated
  issue still open. The fleet part comes only from the inbox flotilla's triage routine publishes every cycle,
  `~/signal-fleet/export/inbox.json` (schema `fleet_inbox/v1`; `HUB_FLEET_INBOX` overrides the path),
  never from the fleet's ledgers or queue: a document older than an hour is shown with `stale: true`,
  another schema version is refused. The open escalated issues come from
  GitHub with `~/assistant-github-readonly.env` (Issues read on the five repos the fleet files into, listed
  in `src/hub-sources.js` `FLEET_REPOS`); a repo GitHub refuses is named in `unreadable`. The assistant reads
  it one list at a time, `www/fleet/needs-you.json` and `open-escalated.json` (count and finished lines),
  as `getFleetQueue(list)`; `fleet.json` is for scoring.
  And `www/slo.json` (served at `/slo.json`): every catalogue SLI's ratio over 28 d, 7 d and 1 d, objective, budget
  left, state and 28 daily values, which the page reads (no number is computed twice). The job also pushes
  `hub_slo_ratio{service,sli,window}`, `hub_slo_objective{service,sli}` and `hub_slo_budget_left{service,sli}` so Grafana
  graphs the same numbers, and records `hub_slo_last_success_timestamp`. It runs after the heartbeat, on its own: a
  failure there is logged on the job's line (`service levels failed: ...`) and never changes the rest of the job or its
  exit code. `node status-job.js --slo-only` runs just this part (writes `slo.json`, pushes the gauges).
  And `www/alert-noise.json` (served at `/alert-noise.json`; operator, 2026-12-03): each alert rule's firings over
  7 days from Grafana's state history (`alertNoise` in `src/hub-status.js`): fired, cleared by itself within 30 min,
  median firing length, firing now, muted. A rule that fired 5+ times or cleared by itself 3+ times is **noisy**:
  a structural problem, fixed at the cause or relaxed in `rules.yaml`. The Levels tab draws the table; the
  Monday briefing lists the noisy rules (a "Noisy alerts" section and one needs-you line).
  `status.json` also carries `assistantSpend`: the chat route's answers by backend (model groups `assistant`,
  `assistant-cloud`, `second-brain`, `vision`, `vision-cloud`; backends `x3` and `dgx`, free, `alibaba`, the
  cloud step since 2026-12-04 at list price on a prepaid plan, and `openrouter`, the cloud step before) per
  Spend-tab window, read from the mini LiteLLM's spend log through `docker exec litellm-postgres psql` (the
  container's own credentials), and pushed as `hub_assistant_calls` / `hub_assistant_usd{backend,window}`
  for the Spend tab's "Chat route: which backend answered" cards.
  It also carries `planUsage` (`planUsage` in `src/hub-status.js`): the Alibaba token plan's tokens and calls by
  purpose, for today (UTC) and a rolling 7 days, from the same spend log. The plan is a subscription ($0 a call),
  so no dollars. A call is on the plan when its `api_base` contains `token-plan`; the purpose is the key alias
  (`ali-tryout` coding, `assistant-ui-eval` chat, `chat-bakeoff` grading, joined from `LiteLLM_VerificationToken`)
  unless the model group says it (`assistant-cloud` / `vision-cloud` chat, `bakeoff-*` coding bake-off,
  `chatbake-grader-*` grading); anything else is other. Pushed as `hub_plan_calls` / `hub_plan_prompt_tokens` /
  `hub_plan_completion_tokens{purpose,window}` and `hub_plan_model_calls` / `hub_plan_model_tokens{purpose,model,window}`
  for the Spend tab's "Alibaba plan usage by purpose" cards (fixed windows, not the tab's period selector).
  And `anthropicUsage` (since 2026-12-14): the two Anthropic API accounts' dollars (LiteLLM's list-price estimate),
  calls and tokens for today, 7 and 30 rolling days, from the same spend log where `api_base` is
  `api.anthropic.com`. `claude-auto-*` is account A (automation); every other Anthropic group (`claude-eval-*`, the
  Claude eval arms) is account B (evals). Each plan's credit is $200 a billing cycle; the gateway does not know the
  billing day, so the card shows 30 days against $200. Pushed as `hub_anthropic_usd` / `hub_anthropic_calls` /
  `hub_anthropic_tokens{account,window}` and `hub_anthropic_model_usd` / `hub_anthropic_model_calls{account,model,key,window}`
  (`key` is `master` for master-key calls) for the Spend tab's "Anthropic API credits" cards.
- **The Automation tab** (since 2026-11-23, was Fleets; `#fleets` still opens it). One time frame throughout: counts
  and spend over the last 7 days against the 7 before, lines over 14 days, states as they are now. Flotilla first, one card per
  fleet with a row per routine from `flotilla_run`, `flotilla_routine_last_success_timestamp_seconds`,
  `flotilla_routine_freshness_seconds` and `flotilla_spend_day_usd`, each linking to the routine in flotilla's UI;
  then every fleet, triage included, as one shared row (runs, failures by cause, spend, typical run, from flotillad's "run end"
  log lines, the last failure in its own words, plus ops' off-site backup age, platform's heartbeat pass rate and
  bug-fix's routable issues, and a Cases card from flotilla_cases_open and flotilla_case_moves_total: open by status,
  waiting for your approval, all-time opened and closed); then n8n (up, version and active workflows from its metrics; one card per RFC-0014
  case with its flows' runs (n8n_workflow_*_total) and flotilla's hook calls; the
  flows in `infra/n8n/flows` and the egress allowlist, read when `src/gen.sh` runs; Egress 7d from the proxy's log lines). Paused or stopped routines are
  not in the metrics, so they show as grey (nothing recent), not as paused.
- **Spend tab links** (2026-11-23): the mini LiteLLM UI, the LLM Gateway dashboard, OpenRouter activity and the
  four vendor consoles. The VPS LiteLLM has no UI on the tailnet.
- **Direct spend on the Spend tab** (since 2026-11-23): calls the mini LiteLLM sends straight to DeepSeek, Qwen
  (Alibaba), Z (GLM) or Kimi (Moonshot), not through OpenRouter.
  - **Which models count:** `src/gen.sh` builds `DIRECTMODELS` from `infra/litellm/config.yaml`. That is every alias
    whose `api_base` is one of those vendors' APIs, or a native `deepseek/` `moonshot/` `dashscope/` `zai/` model.
    A new direct alias appears on the next `src/gen.sh` with no Hub change.
  - **Where the numbers come from:** the page reads those models' rows from `LiteLLM_DailyUserSpend`
    (`litellm-pg`) for the same completed UTC days.
  - **Where they show:**
    - the "Direct to vendors" totals card, with one line per vendor even at $0;
    - source `Direct` in the model table, with its own filter;
    - the vendor cards (`OpenRouter + Direct` with both amounts);
    - the callers' and projects' "direct" tokens.
  - **Not counted as local:** before this, the gateway's non-OpenRouter rows were all "local", so these paid
    calls were shown as free local tokens.
  - **What the dollars mean:** LiteLLM's estimate from the list prices set on each alias, not the vendor's bill.
    Qwen's aliases are on a prepaid token plan, priced at list for comparison.
  - **Credit left** (the "Direct vendor credit left" card): DeepSeek and Kimi only, read by
    `infra/mini-metrics/vendor-balance.py` from their own balance APIs with the gateway's keys
    (`vendor_balance_amount{vendor,currency,kind}`, in the vendor's currency: DeepSeek may report CNY). Z has no
    documented balance API; Alibaba's needs an AccessKey, and Qwen is on a token plan. The card says so instead of
    showing $0. No alert reads it yet.
  - **Not covered:** a low-credit alert for these two, and direct calls through prod's gateway (none so far;
    prod pushes `litellm_model_*` by provider, which the tab does not split by vendor).
- `src/briefing-job.js` — the morning briefing (RFC-0008 use case H1), at 07:00 (launchd
  `com.homelab.hub-briefing`): needs-you first, then the night (alert changes from Grafana's state
  history, containers started, new GlitchTip issues), numbers, all-green. Every number comes from
  code; the model (`assistant`, the chat route, through the mini's LiteLLM, key `~/hub-briefing-litellm.env`)
  writes only the two-sentence opening, and the briefing goes out without it if it fails. Writes
  `www/briefing/<date>.html` and `index.html` (the last 30 kept; `https://hub.tail6d0ed4.ts.net/briefing/`),
  pushes the headline to the phone through Home Assistant (`notify.mobile_app_iphone`, token
  `~/home-automation-secrets/ha-token`), records `hub_briefing_last_success_timestamp` (alert
  `hub-briefing-missing`). `node briefing-job.js --dry-run` builds the page without pushing.
- `src/hub-engines.js` — the "Docker disk" section in the mini, DGX and X3 columns (operator, 2026-11-27): each
  engine's images, build cache, volumes and containers, what docker counts as reclaimable, and its weekly
  prune (when, what it freed; `docker-prune` on the mini's production engine, `dev-engine-prune` on the X3's
  dev engine; the DGX has none, its vLLM images must stay). The sizes come hourly from
  `mini-metrics/engine-df.py` (`docker_engine_*{box,engine,type}`), run by `mini-metrics/push.sh`,
  `dgx-scrape/push.sh` (inside its existing SSH) and `infra/x3/x3-host.sh`. Tests: `test/test_engines.js`.
- `src/ci-job.js` + `src/hub-ci.js` — the CI tab (RFC-0011, phase A). `src/ci-job.js` runs every 5 minutes (launchd
  `com.homelab.hub-ci`), reads only, and writes `www/ci.json` (served at `/ci.json`: `www/` is mounted whole,
  so `nginx/default.conf` needs no change) and the `gh_*` gauges. `src/hub-ci.js` holds the status semantics (a job
  waiting over 5 min amber, over 30 min red; a runner offline under 15 min amber, 15 min or more red; a failed
  or timed-out job red; a repo with half of 3 or more jobs failed red; a `ci.json` older than 15 min grey) and
  draws the tab from `ci.json`; the page computes nothing else. Tests: `test/test_ci.js` (the module, and the
  collector over `test/fixtures-ci/`, saved answers of the real API for the five repos, plus the job as a process
  against a fake VictoriaMetrics); `test/test_page.js` runs the tab's page code (routes, fetches, refresh, filters) and
  checks the wiring in `src/gen.sh`.
  - **The drill-down.** Spend's period row (This month, Last 30 days, Last 7 days, Yesterday; completed UTC
    days, `#ci/<period>`, default 30 days), then cards for the chosen period: runs, jobs, minutes on the self-hosted
    runners (X3 and ci-1) and on GitHub, success rate, median queue wait, estimated GitHub minutes saved, each against the period of the
    same length before it, with "Today so far" the one live row. The collector holds 30 days, so a period whose
    previous one starts before the oldest record (`stats.since`) is not compared. Runs and Success rate open
    the past runs of the period (`when: period`); a per-repo table for the period; a card per runner
    (state, the run it is on, jobs and minutes in 24 h; runners are per repo because `chipi` is a personal
    account). The saved estimate is self-hosted minutes at $0.008 a minute (GitHub's Linux 2-core list price, `GH_RATE_USD_PER_MIN`);
    wall-clock understates billed minutes (each job rounds up to a minute) and free minutes are not subtracted.
    The success rate is succeeded of succeeded plus failed runs; cancelled runs are shown apart. Past runs are
    paged client-side, 25 a page, over the last 30 days or the chosen period, filtered by repo and result; the
    page and filters live in the hash (`#ci/runs/<page>/<repo>/<result>[/<period>[/period]]`), a run is `#ci/run/<repo>/<id>` (repo without `chipi/`).
    Each run row links to our run page and, small, to GitHub's.
  - **The cards after them**, each against the period before like the others; the first two exist once per box
    (X3 and ci-1, the second CI box, 2026-12-21), the series are named `x3_ci_*` on both and told apart by `box`:
    - *Slot pressure (X3)* and *Slot pressure (ci-1)*: the share of the period in which a job waited for a job slot on
      that box (`avg_over_time((x3_ci_jobs_waiting_for_slot{box="<box>"} > bool 0)[<period>:1m])`), with the longest wait
      (`x3_ci_slot_wait_oldest_seconds`) and the peak `x3_ci_slots_held` of `x3_ci_slots_total`. The cards read by
      the page itself, from VictoriaMetrics through `/vm` (`HubCi.slotStats(q, stats, period, box)`, again after 2
      minutes); `&mdash;` and a note when `/vm` does not answer. The X3's opens the Grafana runners board; the ci-1
      card does not, because that board's queries are `box="x3"`.
    - *Runner use (X3)* and *Runner use (ci-1)*: the box's job wall-clock seconds of the period over (its runners
      registered now x the period's seconds); top 3 repos by its minutes and the runners online now. The minutes per box
      are `stats.<window>.minBox` (`{x3, "ci-1"}`, from the runner name prefix in the ledger); a `ci.json` from before
      it has only the X3's, from all self-hosted minutes, and ci-1 shows `&mdash;`. The period before uses today's
      runner count.
    - *Flaky jobs*: jobs that failed (or timed out) on one attempt and succeeded on a later attempt of the same run,
      counted when the later attempt finished (`stats.<window>.flaky`, top 5 job names in `flakyTop`). The collector
      reads the jobs of each run's latest attempt, so a failed attempt is known only if a collection read it before the
      re-run replaced it (the ledger rows now carry the job name and attempt; older rows carry neither and are not
      matched). A run whose retry failed too is not counted.
    - *Time lost*: minutes of finished jobs that failed or were cancelled, split self-hosted / GitHub, plus the minutes self-hosted jobs
      waited beyond the first 60 s between being created and starting (`stats.<window>.lost`:
      `{failed, cancelled: {self-hosted, hosted}, queueX3}`); the big number is the sum. A `ci.json` from before these
      fields shows `&mdash;` on Flaky jobs and Time lost.
  - **Slowest steps on self-hosted vs GitHub** (under the per-repo table, following the period). `ci.json` `steps` is
    `{<period>: [{id, repo, workflow, job, step, x3: {med, n}, gh: {med, n} | null, lost, x3Prev: {med, n} | null}],
    windows: {<period>: {from, to, prevFrom, prevTo, prevHeld}}}`: the successful steps of successful jobs per (repo,
    workflow, job, step) in the period's window [from, to) (ISO, UTC days); `id` is 12 hex of a hash of those four, the
    same in every period and snapshot (a renamed step is a new row), `x3` being the self-hosted runners (named `x3-*` or `ci-<n>-*`, both boxes together; the field keeps its name for
    the snapshot readers) and GitHub the hosted ones; only steps with a self-hosted sample; medians in seconds. Ranked by `lost` = (self-hosted median - GitHub median, at
    least 0) x self-hosted runs (a step GitHub never ran: the whole self-hosted time, `gh` null), the top 15 a period. `x3Prev` is the self-hosted
    median in the window before, null when it had none or the collector does not hold all of that window. Steps are read
    from `ci-runs/` (the state keeps jobs, not steps), opening only runs with a job in the windows. A row links to the
    repo's runs of the period.
  - **Files the job writes** next to `ci.json` (`www/`, tailnet-only like everything else, no new exposure):
    `ci-state.json` (30 days of runs with their jobs, a ledger of finished jobs, the logs already fetched),
    `ci-runs/<repo>/<run_id>.json` (run header, jobs, steps; written when the run is read, pruned with the 30 days;
    about 9 KB a run), `ci-logs/<repo>/<job_id>.txt` (ANSI codes stripped, the last 600 lines plus every
    `##[error]` line from before them with its line number, up to 50; lines cut at 2000 characters). Logs are fetched
    once per finished job (`GET actions/jobs/<id>/logs`, a redirect followed without the token), for the newest 200
    jobs only, at most 40 a collection; a log not yet fetched says so on the run page; files of jobs that leave the
    newest 200 are deleted. A 404 within an hour of the job ending is retried, later it is given up on.
  - **API budget.** Runs: up to 4 pages of 100 per repo while they are inside 30 days; jobs of a run once (at most
    100 first reads per repo per collection, so a first run backfills 30 days over a few runs); open runs every time.
    Logs as above. `ci.json` lists at most 1000 runs (~0.7 MB); the history is only as old as the collector's reads.
  - **Fixtures** (`test/fixtures-ci/`) are `gh api` GETs of 2026-11-26 trimmed to the fields used (runs: sha, first
    line of the commit message, actor; jobs: steps), plus two real job logs (`log-<repo>-<job>.txt`, GitHub-masked,
    one CI-only database password replaced by `***`).
  - **What it reads** (GET only, `api.github.com`), for every chipi repo that runs Actions (15 since 2026-11-27,
    `HUB_CI_REPOS`; chipi/bathys and chipi/fintel since 2027-01-01); runners only on the six with self-hosted runners
    (`HUB_CI_RUNNER_REPOS`: closelistening-studio, -common, -player, -integration, chipi/infra, chipi/fintel, the last
    on ci-1 since 2027-01-01), and only those feed the queue gauges and the long-queue alert.
    Each repo's public/private flag (`/repos/<repo>`) splits GitHub minutes into free (public) and billed (private).
    First-seen runs' jobs are read at most 100 per repo and 150 over all repos per collection (`HUB_CI_JOBS_BUDGET`),
    so the first fill of the 30 days takes a few hours; ci.json lists the newest 3,000 runs and says so when capped:
    `actions/runners` (name, status, busy, labels; the machine is the runner name's prefix,
    `x3` or `ci-<n>` (`<machine>-<repo>-<n>`), because `linux-x64` is a label several boxes share; with no known prefix, the first label that is not
    `self-hosted`/`linux`/`x64`; today `x3` and `ci-1`), `actions/runs?per_page=50`, and `actions/runs/<id>/jobs` for each
    run that is queued, running or finished in the last 24 h (queue wait = started - created, duration =
    completed - started, `where` = self-hosted if the job's labels say so). A finished run's jobs are read once
    and kept in `www/ci-state.json`, which also keeps a ledger of finished jobs for 30 days: the 30 d minutes
    count from the 30 days of runs the collector read (it backfills the newest runs on its first collections).
  - **Token: the assistant's read-only token**, `~/assistant-github-readonly.env` (`GITHUB_TOKEN=...`, the
    same file `src/hub-sources.js` reads for Issues; override `HUB_CI_TOKEN_FILE`). No new file. That token must
    also cover the runner repos with **Actions: Read** (runs and jobs) and **Administration: Read** (the
    runners list), and the private repos among the rest with Actions: Read (public repos' runs and logs read with any token), both needed and verified on the mini on 2026-11-26 (reported by the operator's check: with the
    permissions missing, the runners and runs endpoints both answered 403; with them, 200 on all five repos). The
    token's row in `docs/recipes/agent-access.md` lists them. A repo the
    token cannot read shows as an error on the tab, the job exits 1, and the heartbeat is not written, so
    `gh-ci-collector-stale` fires after 20 minutes. The token is never logged.
  - **Gauges** (VictoriaMetrics, labels bounded: no per-job series): `gh_runner_up`, `gh_runner_busy`
    `{repo,runner,machine}`; `gh_jobs_queued`, `gh_job_queue_seconds_max` `{repo}`; `gh_jobs_finished_24h`
    `{repo,conclusion}`; `gh_minutes_24h` `{repo,where}`; `gh_ci_collector_last_success_timestamp`.
  - **Alerts** (`infra/observability/backend/grafana/provisioning/alerting/rules.yaml`, beside
    `hub-status-stale`): `gh-runner-offline` (offline 15 min), `gh-job-queued-long` (waiting over 30 min),
    `gh-ci-collector-stale` (no full read for 20 min).
  - **Try it without a token:** `HUB_CI_FIXTURES=fixtures-ci HUB_CI_NOW=1795730580 HUB_CI_OUT=/tmp/ci/ci.json
    HUB_VM=http://127.0.0.1:1 node ci-job.js` (the push fails and is reported; the file is written).
  - **Install** on the mini: add `com.homelab.hub-ci` to the install loop below, after putting the token's
    new permissions in place; check `/tmp/hub-ci.log` and `www/ci.json`, then `bash gen.sh` for the tab.
    **Rollback:** `sudo launchctl bootout system/com.homelab.hub-ci; sudo rm /Library/LaunchDaemons/com.homelab.hub-ci.plist`,
    delete the three `gh-*` rules and the CI tab from `src/gen.sh`; the `gh_*` series age out of VictoriaMetrics,
    `www/ci.json` and `www/ci-state.json` can be deleted.
- `src/hub-sources.js` — where the jobs read from (the mini's localhost services and token files).

Install the jobs (system LaunchDaemons running as the operator, from this checkout, as the
mini-metrics jobs do):
```sh
for j in hub-status hub-briefing hub-ci; do
  sudo cp com.homelab.$j.plist /Library/LaunchDaemons/ && sudo chown root:wheel /Library/LaunchDaemons/com.homelab.$j.plist
  sudo chmod 644 /Library/LaunchDaemons/com.homelab.$j.plist && sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.$j.plist
done
# undo: sudo launchctl bootout system/com.homelab.<job>; sudo rm /Library/LaunchDaemons/com.homelab.<job>.plist
```

## Reminders (`config/reminders.json`)

The operator's dated to-dos: a token to renew, a key that expires. Each entry is `text`, `due`
(`YYYY-MM-DD`), `warn_days` and optionally `link` and `about`. `HubStatus.reminders` decides, from the
list and the clock: an entry shows from `warn_days` before its date, and is overdue after it.
- **The page:** a notice bar (`remindbar`). Coming entries are amber and counted in the Notices
  summary. Overdue ones are red, so they are also in the critical bar on every tab. An entry the
  module does not understand shows as a plumbing bar that names it.
- **The briefing:** in Needs you. Overdue ranks beside a site down, coming beside the fleet's queue.
  The first three items go to the phone with the 07:00 push.

To add one: edit `config/reminders.json`, push, then on `svc-1` pull and run `bash src/gen.sh`. The page embeds the list
when it is generated; the briefing reads the file at each run. `test/test_status.js` fails on an entry it
does not understand, so CI catches a typo.

## Not in git (on svc-1, gitignored)
`www/` (everything in it is generated; the page holds the logins table). On the mini, `.htpasswd` and
`.basic-auth-cred` are left over from the basic auth removed on 2026-10-24.

## Credentials

GlitchTip, Langfuse, umami and n8n run on svc-1 since ADR-0016 wave 2, and their `.env` files live there. The hub keeps
only what this page shows or uses, in svc-1's `~/hub-credentials.env` (mode 600, not in git), under the services' own names:
`DJANGO_SUPERUSER_EMAIL`, `DJANGO_SUPERUSER_PASSWORD` (GlitchTip), `LANGFUSE_INIT_USER_EMAIL`,
`LANGFUSE_INIT_USER_PASSWORD`, `UMAMI_ADMIN_PASSWORD` (the table and `src/hub-sources.js`'s Umami source), `N8N_OWNER_EMAIL`,
`N8N_OWNER_PASSWORD`. When one of those logins changes on svc-1, change it here too.

The other secret files, all marko's, mode 600, in `svc-1`'s home and mounted read-only into `hub-jobs`:

| File | Variable | For |
|---|---|---|
| `~/signal-fleet/fleet-gateway.env` | `GRAFANA_TOKEN`, `GLITCHTIP_TOKEN` | alert history and the banner; GlitchTip issues |
| `~/hub-briefing-litellm.env` | `LITELLM_API_KEY` | the briefing's two-sentence opening |
| `~/home-automation-secrets/ha-token` | the whole file | Home Assistant: house state, the briefing's phone push |
| `~/assistant-github-readonly.env` | `GITHUB_TOKEN` | the CI tab (read-only) |

`src/gen.sh` also reads, when it builds the page: the backend's and LiteLLM's `.env` files (Grafana's admin login,
the LiteLLM master key, for the table), `~/assistant-ui-eval-accounts.env` and `~/homelab-hub.env`.

## Deploy and refresh

On `svc-1`, in `/srv/deploy/agentic-ai-homelab/infra/homelab-home`, after a `git pull`:

```sh
docker compose -f docker-compose.yml -f docker-compose.svc-1.yml up -d --build   # the page and hub-jobs
bash src/gen.sh                                      # rebuild the page after a gen.sh or hub-*.js change
docker restart hub-jobs                              # pick up a change to the jobs' code (it is bind-mounted)
docker exec hub-jobs node src/scheduler.js status    # run one job now: status, ci or briefing
```

- **The page holds the logins table,** so `gen.sh` writes it mode 640 to marko's private group on `svc-1` (600 where
  the group is shared, as on the mini). `nginx/40-hub-group.sh` puts the container's nginx user into that group
  (gid 1000) at start; `group_add` alone does not reach nginx's workers.
- **`hub-jobs`'s docker group** is `svc-1`'s gid 983 (`docker-compose.svc-1.yml`); on another host, use its
  `stat -c %g /var/run/docker.sock`.
- **Tests:** `for t in test/test_*.js; do node "$t"; done` (CI runs them on every change to this folder,
  `.github/workflows/homelab-home.yml`).
- **Rollback to the mini** (until 2026-12-31): on `svc-1` `docker compose ... stop`; on the mini
  `docker compose up -d` here and, per job, `sudo launchctl enable system/com.homelab.hub-<job>` then
  `sudo launchctl bootstrap system /Library/LaunchDaemons/com.homelab.hub-<job>.plist` (the installed plists point
  at the old paths, so copy `deploy/mini/` over them first); then point Caddy's `hub` route back at
  `homelab-home:80`.

## Related

- Systems index: [`infra/README.md`](../README.md)
- Global docs: [Pillar 2 — Local AI infra](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/local-ai-infra.md)
