#!/usr/bin/env python3
"""Check rule enrich-common-storylines-refused against VictoriaLogs itself, over a fixture.

Common's vllm_storyline_gate refuses a storylines run it cannot serve and emits storylines.refused the way
storylines.run is emitted (emit_event: _msg and event_type are the event's name; prod's storylines.run lines on svc-1,
2026-12-31, carry event_type as a field). This ingests fixtures/storylines-refused-events.jsonl into a SCRATCH
VictoriaLogs and runs the rule's own expression. Expected: one row per error_class for the two prod refusals, and
nothing for stage's refusal, a storylines.run or a plain-text line without event_type.

    docker --context dev run -d --rm --name vl-refused-check -p 127.0.0.1:19428:9428 \
        victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 storylines_refused_replay.py
    docker --context dev stop vl-refused-check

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
FIXTURE = os.path.join(HERE, "fixtures", "storylines-refused-events.jsonl")
UID = "enrich-common-storylines-refused"
WANT_CLASSES = ["storyline_gate_model_mismatch", "storyline_gate_unavailable"]
WANT_RUNS = ["r-mismatch", "r-model"]
WINDOW = {"start": "2026-12-31T00:00:00Z", "end": "2026-12-31T04:00:00Z"}


def query(base, q):
    out = urllib.request.urlopen(f"{base}/select/logsql/query", urllib.parse.urlencode({"query": q, **WINDOW}).encode(),
                                 timeout=30).read().decode()
    return [json.loads(line) for line in out.splitlines() if line.strip()]


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 storylines_refused_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rule = drift.repo_rules(f.read()).get(UID)
    if rule is None:
        print(f"FAIL: no rule {UID} in rules.yaml")
        return 1
    run = uuid.uuid4().hex
    with open(FIXTURE) as f:
        body = "".join(json.dumps({**json.loads(line), "check_run": run}) + "\n" for line in f if line.strip())
    params = urllib.parse.urlencode({"_time_field": "ts", "_stream_fields": "instance,service"})
    req = urllib.request.Request(f"{base}/insert/jsonline?{params}", data=body.encode(),
                                 headers={"Content-Type": "application/stream+json"})
    urllib.request.urlopen(req, timeout=30)
    time.sleep(2)
    expr = next(q["model"]["expr"] for q in rule["data"] if q.get("refId") == "q")
    rows = query(base, f"check_run:{run} {expr}")
    classes = sorted(str(r.get("error_class")) for r in rows)
    counts = sorted(int(r.get("n", 0)) for r in rows)
    runs = sorted(str(r.get("run_id")) for r in query(base, f"check_run:{run} {expr.split('|', 1)[0].strip()} | fields run_id"))
    good = classes == WANT_CLASSES and counts == [1, 1] and runs == WANT_RUNS
    print(f"{UID}: {expr}\n  rows {classes} counts {counts} (expected {WANT_CLASSES}, [1, 1]); "
          f"matched {runs} (expected {WANT_RUNS}): {'ok' if good else 'WRONG'}")
    print("PASS" if good else "FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
