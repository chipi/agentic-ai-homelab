#!/usr/bin/env python3
"""Check rule enrich-common-storylines-refused against VictoriaLogs itself, over a fixture.

Common's vllm_storyline_gate refuses a storylines run it cannot serve. It logs, from topic_theme_clusters (the logger
and container of registry-bad's line), "storylines: refused error_class=... refusal=... model_id=... run_id=...", and
emits storylines.refused. The rule reads the plain line: on prod, emit_event's fields reach VictoriaLogs only through
the run's events artifact (source=artifact), and the container's raw podcast_scraper.events line keeps its JSON in _msg.
The fixture is Ingestion's real pair (slice 2, 98e5923d) in prod's stored shapes, a synthetic second class, and lines
that must not match: stage's refusal, a healthy registry line and the raw events logger line. Expected: one row per
error_class for the two prod plain lines, the event not counted again.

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
WANT_CLASSES = ["GateModelMismatch", "GateUnavailable", "StorylineThemeVectorsMissing"]
WANT_RUNS = ["e0f78005-1500-4da5-9b02-15a01b9661f1", "r-mismatch", "r-tvm"]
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
    lines = query(base, f"check_run:{run} {expr.split('|', 1)[0].strip()} | fields _msg")
    runs = sorted(m.split("run_id=", 1)[1].split()[0] if "run_id=" in m else "?" for m in (r.get("_msg", "") for r in lines))
    good = classes == WANT_CLASSES and counts == [1] * len(WANT_CLASSES) and runs == WANT_RUNS
    print(f"{UID}: {expr}\n  rows {classes} counts {counts} (expected {WANT_CLASSES}, one each); "
          f"matched {runs} (expected {WANT_RUNS}): {'ok' if good else 'WRONG'}")
    print("PASS" if good else "FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
