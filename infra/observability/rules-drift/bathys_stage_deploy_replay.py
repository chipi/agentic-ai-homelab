#!/usr/bin/env python3
"""Check rule bathys-stage-deploy-failed against VictoriaLogs itself, over a fixture.

The ci-ops-poller writes every completed chipi/infra workflow run as an event_type:ci_run line (repo, workflow = the
run's title, status, run_id). fixtures/bathys-stage-deploy-runs.jsonl holds the seven real deploy-bathys-stage runs of
2026-12-30 and 12-31 (2 failure, 5 success) as svc-1's VictoriaLogs stored them, plus three that must not match: a
failed deploy-fintel-stage run, a failed run of the same title in another repo, and a cancelled bathys run.
Expected: one row each for the two real failures, 52810965216 and 52811340932.

    docker --context dev run -d --rm --name vl-bathys-check -p 127.0.0.1:19428:9428 \
        victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 bathys_stage_deploy_replay.py
    docker --context dev stop vl-bathys-check

It writes to the URL it is given, so it takes no default. Exit 0 when the rule matches as expected, 1 otherwise, 2 on usage.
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
FIXTURE = os.path.join(HERE, "fixtures", "bathys-stage-deploy-runs.jsonl")
UID = "bathys-stage-deploy-failed"
WANT_RUNS = ["52810965216", "52811340932"]
WINDOW = {"start": "2026-12-30T00:00:00Z", "end": "2027-01-01T00:00:00Z"}


def query(base, q):
    out = urllib.request.urlopen(f"{base}/select/logsql/query", urllib.parse.urlencode({"query": q, **WINDOW}).encode(),
                                 timeout=30).read().decode()
    return [json.loads(line) for line in out.splitlines() if line.strip()]


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 bathys_stage_deploy_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rule = drift.repo_rules(f.read()).get(UID)
    if rule is None:
        print(f"FAIL: no rule {UID} in rules.yaml")
        return 1
    run = uuid.uuid4().hex
    with open(FIXTURE) as f:
        body = "".join(json.dumps({**json.loads(line), "check_run": run}) + "\n" for line in f if line.strip())
    params = urllib.parse.urlencode({"_time_field": "ts", "_stream_fields": "app,env,event_type"})
    req = urllib.request.Request(f"{base}/insert/jsonline?{params}", data=body.encode(),
                                 headers={"Content-Type": "application/stream+json"})
    urllib.request.urlopen(req, timeout=30)
    time.sleep(2)
    expr = next(q["model"]["expr"] for q in rule["data"] if q.get("refId") == "q")
    rows = query(base, f"check_run:{run} {expr}")
    runs = sorted(str(r.get("run_id")) for r in rows)
    counts = sorted(int(r.get("n", 0)) for r in rows)
    good = runs == WANT_RUNS and counts == [1] * len(WANT_RUNS)
    print(f"{UID}: {expr}\n  rows {runs} counts {counts} (expected {WANT_RUNS}, one each): {'ok' if good else 'WRONG'}")
    print("PASS" if good else "FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
