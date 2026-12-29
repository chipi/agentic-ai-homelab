#!/usr/bin/env python3
"""Check rule podcast-derive-step-failed against VictoriaLogs itself, over a fixture.

RFC-145 (Close Listening's nightly as a chain of processes) keeps a failed derive link's exit code,
so the job row stays green and the failure shows only as a `corpus_derive.completed` event with
status `failed`. Until Public's chain emits it there is nothing live to replay, so this ingests
fixtures/derive-failed-events.jsonl (field shape from the RFC's Events section and Public's
emit_event, as `pipeline_run.completed` reaches VictoriaLogs) into a SCRATCH VictoriaLogs and runs
the rule's own expression from rules.yaml over it. Expected: exactly one hit, the failed prod derive
(not a failed index, a succeeded derive, nightly_chain.completed, or another instance).

    docker --context dev run -d --rm --name vl-derive-check -p 127.0.0.1:19428:9428 \
        victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 derive_failed_replay.py
    docker --context dev stop vl-derive-check

It writes to the URL it is given, so it takes no default: never point it at the mini's VictoriaLogs.
Exit 0 when the count is 1, 1 otherwise, 2 on usage.
"""
import json
import os
import sys
import time
import uuid
import urllib.parse
import urllib.request

import drift

HERE = os.path.dirname(os.path.abspath(__file__))
RULES = os.path.join(HERE, "..", "backend", "grafana", "provisioning", "alerting", "rules.yaml")
FIXTURE = os.path.join(HERE, "fixtures", "derive-failed-events.jsonl")
UID = "podcast-derive-step-failed"


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 derive_failed_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rule = drift.repo_rules(f.read()).get(UID)
    if rule is None:
        print(f"FAIL: no rule {UID} in rules.yaml")
        return 1
    expr = next(q["model"]["expr"] for q in rule["data"] if q.get("refId") == "q")
    # Each line carries _msg = event_type and event_type itself, as prod's run events reach
    # VictoriaLogs (Alloy keeps both); _msg_field=event_type would move the field away.
    params = urllib.parse.urlencode({"_time_field": "ts", "_stream_fields": "instance,service"})
    # Each run tags its lines and reads only them, so a store that kept an earlier run's lines
    # still gives this run's count.
    run = uuid.uuid4().hex
    with open(FIXTURE) as f:
        body = "".join(json.dumps({**json.loads(line), "check_run": run}) + "\n" for line in f if line.strip())
    # urllib's default form content type makes VictoriaLogs read the body as form fields and
    # ingest nothing (vl_rows_ingested_total 0, HTTP 200).
    req = urllib.request.Request(f"{base}/insert/jsonline?{params}", data=body.encode(),
                                 headers={"Content-Type": "application/stream+json"})
    urllib.request.urlopen(req, timeout=30)
    time.sleep(2)
    q = urllib.parse.urlencode({"query": f"check_run:{run} {expr}", "start": "2026-12-28T00:00:00Z", "end": "2026-12-28T04:00:00Z"})
    out = urllib.request.urlopen(f"{base}/select/logsql/query", q.encode(), timeout=30).read().decode()
    rows = [json.loads(line) for line in out.splitlines() if line.strip()]
    value = int(rows[0]["value"]) if rows else 0
    # The count alone would pass a filter that matches the wrong single line (status:succeeded
    # matches chain c-ok's derive), so the matched line must be chain c-bad's.
    filt = expr.split("|", 1)[0].strip()
    q = urllib.parse.urlencode({"query": f"check_run:{run} {filt} | fields chain_id", "start": "2026-12-28T00:00:00Z",
                                "end": "2026-12-28T04:00:00Z"})
    out = urllib.request.urlopen(f"{base}/select/logsql/query", q.encode(), timeout=30).read().decode()
    chains = sorted(json.loads(line).get("chain_id") for line in out.splitlines() if line.strip())
    ok = value == 1 and chains == ["c-bad"]
    print(f"expr: {expr}\ncount over the fixture: {value} (expected 1); matched chains {chains} (expected ['c-bad'])")
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
