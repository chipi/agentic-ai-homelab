---
name: deploy-verify
description: Before/after gate for a deploy's telemetry — snapshot before, then check that every service still logs with environment=prod, traces carry the deployed release, scrape jobs are up and counters have series, no GlitchTip issue appeared since the deploy (each new one listed with status), Langfuse app traces carry the release, Umami still receives events, and (orrery) every live JS file's debugId matches an uploaded source-map bundle. Ends with DEPLOY-VERIFY PASS/FAIL. Use when asked to "verify the deploy", "check telemetry after the release", "did anything break since the deploy", or "do source maps resolve".
---

# deploy-verify

After every deploy on 2026-10-16/17, someone wrote a fresh verify script per service by hand.
This is that script, once, for both projects. It is a **gate**: expected against live,
PASS/FAIL. `o11y-prod` is a **review**: patterns and counts over a window. Use both:
- the gate first;
- then `o11y-prod` for anything the gate flags.

## Run (on the mini, through host-run)

```bash
V=~/.claude/skills/deploy-verify/scripts/verify.py
R=~/.claude/skills/host-run/scripts/run.sh

$R homelab $V snapshot --project closelistening --out /tmp/cl-base.json     # before the deploy
# ...deploy, then let it serve traffic for a while (10+ minutes)...
$R homelab $V compare --project closelistening --baseline /tmp/cl-base.json --release 7a6f5cf
$R homelab $V compare --project orrery --since 2026-10-17T08:21:00Z --sourcemaps
```

- **Projects:** `closelistening`, `orrery`, `flotilla` and `evals`. The `PROFILES` table in the script lists
  each one's services, scrape jobs, counters, GlitchTip projects, Langfuse key file, Umami sites,
  live URL, and the `environment` its live lines carry (default `prod`; flotilla's is `operations`).
  Add a project there.
- **`--since`:** use it when there is no baseline, i.e. the time the new version went live.
- **`evals`:** `evals-mcp` logs and traces only at startup and per tool call (`initialize`, `tools/list` and
  `/mcp/health` leave nothing), and its startup lands before the deploy run ends. Before `compare`, make one
  read-only tool call (the server is stateless: no `initialize` needed), or the gate FAILs its logs and traces
  on a healthy server:
  ```bash
  curl -s -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' https://evals.humancopilot.eu/mcp \
    -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"dataset-list","arguments":{}}}' | head -c 200
  ```
- **`--release`:** the `service.version` the deploy's services stamp.
  - **closelistening:** pass the **release id** the deploy shipped (7 hex, the name of
    chipi/closelistening-integration's `releases/<id>.json`). The script reads that file with the
    mini's `gh` and expects `sha-<its public ref>`, which every service stamps. Release 7a6f5cf
    resolves to `sha-c9103c1`. A `sha-<7>` value is used as given. The release id is not the
    stamp: `--release 7a6f5cf` without the resolution would FAIL every trace check.
  - For the other projects, pass the image tag the deploy shipped (`sha-<7>`, ADR-0010), not the
    workflow commit.
  - orrery's web release is `gha-<short sha>` and isn't checked by this flag.

| Check | PASS means |
|---|---|
| logs | each service has prod lines since the deploy. Non-prod lines (dev runs) are INFO; lines with no environment label FAIL. |
| traces | each traced service has traces since the deploy, and `service.version` includes `--release` |
| probe | (orrery) one `GET` to `mcp.orrerylearn.com/mcp` with a `traceparent` whose trace id the script just generated: it must answer the pinned status (401, no token) and **that** trace id must reach VictoriaTraces within 60 s (polled every 5 s). Another status FAILs with it shown; a timeout FAILs with the trace id. Needs a sampler that keeps the span (orrery-mcp: `AlwaysOnSampler`). |
| metrics | every scrape job `up=1`; every listed counter has series over 2 days (`count_over_time`, not an instant query) |
| errors | **no** GlitchTip issue first seen since the deploy. Each new one FAILs the gate on purpose: someone has to look. Its status is shown. |
| langfuse | app traces since the deploy all carry `--release`. LiteLLM's own `litellm-*` traces are ignored. |
| umami | (svc-1's Umami database as `grafana_ro`, sites by id in `UMAMI_SITES`, since 2027-01-01) each site got events since the deploy, with the latest event's time. Zero events is INCONCLUSIVE while the time since the deploy is shorter than the quiet gap before it, from the site's last event to the deploy (sparse traffic: re-run `compare` later), and WARN once it is older. A failed Umami query is a FAIL, not "0 events" |
| sourcemaps | every live `_app/immutable` JS with a debugId has a stored GlitchTip bundle. Unmatched stubs under 1 KB are INFO. |

## Tests

`cd scripts && python3 -m unittest test_verify` covers the `--release` resolution, with `gh` faked.

## Not covered

- Orrery's served JS carries the debug id as `sentry-dbid-<uuid>` (sentryVitePlugin; only the artifact copy
  has `//# debugId=`): the check reads both forms, and fails when no live file has an id.
- A service with no traffic since the deploy shows 0 traces: send it one request and re-run before calling
  tracing broken.
- The MCP probe has no credential for `mcp.orrerylearn.com`, so it sends none; the 401 is still a traced
  request.

- **App behaviour** (user-facing smoke tests): the deploy workflows' own smoke steps do that.
- **The DGX services** (vLLM, pyannote): use `dgx-status` and `infra-drift`.
- **Release names:** GlitchTip release tags aren't checked, because orrery and podcast name
  them differently.
- **An unknown regression with no error:** the gate sees signals, not intent. Read the
  `o11y-prod` output for warnings.
