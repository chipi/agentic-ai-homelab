# Observability correlation: walking one request through every tool

**Why this exists.** A request leaves traces in VictoriaTraces, lines in VictoriaLogs, series in
VictoriaMetrics, an error in GlitchTip and an LLM call in Langfuse. Each tool has its own keys, so
without a map the walk stops at the first hop. This page says which signal goes where, which id joins
which hop, and what was still open as of 2026-10-14 (issue #99). It covers podcast_scraper, this repo
and orrery. Facts below were measured on the live stack or read in code on 2026-10-14; the status of
anything marked "next deploy" was not re-checked since.

## Quick reference

| Signal | Path | Backend (config in this repo) |
|---|---|---|
| Traces | app Python OTel SDK, OTLP http/protobuf, 100% sampled, direct (no collector); delivery workers add manual spans | VictoriaTraces `v0.12.0`, `:10428`, 30-day retention, 5 GiB cap |
| Metrics | app `/metrics` and exporters scraped by Alloy then `remote_write`; fleets and cron scripts push `/api/v1/import/prometheus` | VictoriaMetrics `v1.154.0`, 6 months (`VM_RETENTION`) |
| Logs | Alloy `loki.source.docker/journal/file`, Loki push | VictoriaLogs `v1.52.0`, 30 days |
| Errors | Sentry SDKs (apps, browsers, DGX servers, delivery, LiteLLM) | GlitchTip |
| LLM calls | LiteLLM callback, fleets (Langfuse SDK) | Langfuse |
| Product analytics | player, viewer, orrery | Umami |

Compose file for the backends: [`infra/observability/backend/docker-compose.yml`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/backend/docker-compose.yml).
Endpoints and ports: [Observability endpoints](observability-endpoints.md). Remote senders (prod VPS,
DGX) use the TLS nodes (`vtraces.`, `vm.`, `vlogs.`), not the mini's raw ports.

## Naming: the shared keys

[ADR-0010](../adr/ADR-0010-telemetry-naming-contract.md) sets one vocabulary for every signal:
`namespace`, `service`, `environment`, `instance`. A filter such as `service=player-api` and
`environment=prod` then follows a service across logs, traces and metrics. `environment=operations`
is kept for the fleets and the stack's self-monitoring. Phase A (add `service` and `environment` to
every log source next to the old `app`/`surface`/`env`) shipped 2026-10-14; phases B and C are open
(last section). The log label contract is
[`infra/observability/LOG-STANDARD.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/LOG-STANDARD.md).

## The join keys

| Id | Created by | Found in |
|---|---|---|
| trace id (W3C, 32 hex) | OTel SDK, per request or run | spans; log lines (as `structured_metadata` `trace_id`); GlitchTip `tags.trace_id`; events JSON |
| span id | OTel SDK | spans; OTel-format log lines; events JSON |
| `run_id` | pipeline CLI | pipeline logs `[run=...]`; `episode.process` and `enrichment.enricher` span attributes; events JSON |
| `episode_id`, `feed_id` | pipeline | span attributes; events JSON |
| `correlation_id` | digest scheduler | logs of scheduler, outbox and delivery |
| Sentry event id | GlitchTip | error to trace link is `tags.trace_id` |
| Langfuse `session_id` | LiteLLM gateway | the Langfuse trace; no OTel trace id |

`trace_id` is structured metadata, never a stream label (per-request cardinality; see LOG-STANDARD).

## The walks

### Log to trace

Apps write the trace id in five shapes: `trace=<id>` (access log, pipeline),
`[trace_id=<id> span_id=<id> ...]` (OTel log correlation), `"trace_id":"<id>"` (JSON events), a W3C
`00-<id>-...` traceparent, `sentry-trace`. One regex reads all of them, in two places that must stay
in step:

- Grafana derived field `trace_id` on the VictoriaLogs datasource, "View trace", target
  `victoriatraces-tempo`:
  [`provisioning/datasources/victorialogs.yml`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/backend/grafana/provisioning/datasources/victorialogs.yml).
- The Alloy `loki.process` stage that stores `trace_id` as structured metadata
  ([`hosts/homelab/config.alloy`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/hosts/homelab/config.alloy),
  [`config.alloy`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/config.alloy);
  prod's `base.alloy` and drop-ins live in podcast_scraper). Alloy's own `controller_id="" trace_id=`
  lines are skipped, since those traces are never exported.

### Trace to logs

A Grafana correlation "Logs for this trace" on every span of the Tempo datasource, a phrase search of
the trace id in VictoriaLogs over 30 days. It is not a datasource setting: Grafana 11.6 builds
`tracesToLogsV2` only for Loki, Elasticsearch and a few others, and its provisioner cannot hold
correlations. The definition is in git
([`correlations/correlations.json`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/observability/backend/grafana/correlations/correlations.json))
and `ensure.py` in the same folder applies it after Grafana is (re)created:

```bash
set -a; . infra/observability/backend/.env; set +a
python3 infra/observability/backend/grafana/correlations/ensure.py --check   # drift report, no change
```

### Trace to metrics, metric to trace

`tracesToMetrics` on the Tempo datasource gives "Explore metrics for this span": request rate, p95
latency and 5xx rate for the span's `service.name`, matched to the metric label `service`. The
reverse direction is panel links only; VictoriaMetrics has no exemplars.

### Error to trace

GlitchTip events carry the OTel id as `tags.trace_id`, which is distinct from Sentry's own
`contexts.trace.trace_id`. The triage fleet follows `tags.trace_id`. On 13 real issues, traces found
rose from 0 to 4; the rest are labelled "not found" or "no trace_id" (as of 2026-10-14). An error
raised outside a span has no trace id.

### LLM call to Langfuse

By `session_id` through the LiteLLM gateway (verified with a probe, 2026-10-14). There is no OTel
trace id in Langfuse.

### Pipeline run

By the `run_id` span tag: one run gave 3 traces and 106 log lines (2026-10-14). Digest delivery: the
scheduler, outbox and delivery logs share `correlation_id`, and delivery to player-api is one trace
(traceparent).

## Verification

Check against live data, not the config.

1. Take a real trace id (from a span in Grafana Explore, VictoriaTraces Tempo datasource).
2. Logs: query VictoriaLogs for the id as a phrase over the last 30 days. Lines should come back; the
   derived field on one of them shows "View trace" and opens the trace.
3. Trace: open it; a span's "Logs for this trace" opens the same lines.
4. Structured metadata present on a box:
   `curl -s $VL --data-urlencode 'query=_time:5m AND instance:<box> AND trace_id:* | stats count()'`
   (LOG-STANDARD "Rollout checklist").
5. Correlation drift: `ensure.py --check` exits 1 on drift.
6. Naming: the same `service` and `environment` pair resolves in a span, a log stream and a metric
   series of one service.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Log line has a trace id but no "View trace" | the line's id shape not matched, or a box still runs the old regex | compare the box's Alloy stage with the regex in `victorialogs.yml` |
| "View trace" opens an empty trace | the trace is older than 30 days (the retention), or Alloy's own startup line | search the id in the Tempo datasource directly |
| Trace to logs finds nothing | the app never wrote the id; player-mcp logs carried none before OTel log correlation | search by the line's other keys (`run_id`, `correlation_id`) |
| "Logs for this trace" missing on spans | Grafana was recreated; the correlation is not provisioned | run `ensure.py` |
| Every container re-reads its whole log after a config change | a new label was added on a docker or file source target, which re-keys the read positions | set labels in a `loki.relabel` after the source (ADR-0010) |
| VictoriaTraces crash-loops after a flag change | a duration written `3d` (not a Go duration) crash-looped v0.12.0 for about 2 minutes | write `72h` (`--search.fieldsLookbehind`; fixed in bd4dc79) |
| Spans dropped from a remote sender | the mini's raw published ports are lima's ssh forwarder: 7 of 300 probes from prod hung 12 s | use the TLS node `vtraces.` (0 of 180 lost) |

## Open gaps (as of 2026-10-14, not re-checked since)

None of the items below was re-verified when this page was last edited (2026-12-19); check each against the repo and `NEXT_STEPS.md` before relying on it.

Tracking: `docs/wip/NEXT_STEPS.md`, "Telemetry pipeline, remaining steps".

- **ADR-0010 phases B and C:** identity from compose labels and one Alloy rule per box; consumers
  switch to the new keys (13 dashboard and alert files, `signal-fleet/mvp/correlate.py` (in [chipi/flotilla](https://github.com/chipi/flotilla) since 2026-11-16), the podcast_obs
  MCP, the o11y-prod skill, smoke workflows); the old `app`/`surface`/`env` labels drop 30 days after.
- **Prod deploy pending:** the new trace regex on prod's four Alloy files (0 matches on the box),
  the `service` and `environment` labels, `deployment.environment` on player and operator, trace
  endpoint moved to the TLS node, player-mcp OTel log correlation, public operator logs. All were
  podcast_scraper or orrery local commits for the next deploy; not re-checked since.
- **Langfuse:** prod DGX calls reach it only after the deploy that routes them through the gateway
  (#2342); none carry a run id or trace id. "Metadata to the gateway" was chosen and not built.
- **`run_id` tag on errors raised outside a span:** open.
- **Browser to API traces:** not in scope; browser Sentry has no tracing integration and sends no
  trace headers.
- **Exemplars:** none (VictoriaMetrics).
- **Retention mismatch:** metrics 6 months, traces and logs 30 days; an older id leads nowhere.
- **Not verified after 2026-10-14:** metric series without a `job` (about 700), `player_mcp`
  instance as a container IP, laptop dev pushes with the checkout folder as instance, and pipeline
  one-shot runs' in-process metrics (never collected in prod).
- **Docs drift:** the podcast OBSERVABILITY_RUNBOOK derived-field claim, the observability
  dependency map, ADR-119 status (podcast_scraper) were not re-checked. LOG-STANDARD and the ops
  handbook's trace recipe were updated.
