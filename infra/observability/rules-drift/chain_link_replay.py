#!/usr/bin/env python3
"""Check rules podcast-chain-link-ended and podcast-index-step-failed against VictoriaLogs itself, over a fixture.

After a chained nightly's non-zero exit, the API's job monitor (Public's server/jobs.py at 4f0148041,
_log_chain_after_exit) logs which link ended it: "nightly chain <id>: the <link> link ended <status>; container
exit <N>", or, for a killed index link, "Corpus index subprocess exited <N> (nightly chain <id>: the index link was
killed); ...". Both come from podcast-api (compose-api-1), not podcast-pipeline. This ingests
fixtures/chain-link-lines.jsonl (prod's line shape) into a SCRATCH VictoriaLogs and runs each rule's own expression.
Expected: the chain rule matches only c-bad (not the index form, another instance, the job-finished line or a
pipeline line), and the index rule matches c-idx (the monitor's form) and c-old (the pipeline's own).

    docker --context dev run -d --rm --name vl-chain-check -p 127.0.0.1:19428:9428 \
        victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 chain_link_replay.py
    docker --context dev stop vl-chain-check

It writes to the URL it is given, so it takes no default. Exit 0 when both match as expected, 1 otherwise, 2 on usage.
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
FIXTURE = os.path.join(HERE, "fixtures", "chain-link-lines.jsonl")
EXPECT = {"podcast-chain-link-ended": ["c-bad"], "podcast-index-step-failed": ["c-idx", "c-old"]}
WINDOW = {"start": "2026-12-28T00:00:00Z", "end": "2026-12-28T04:00:00Z"}


def query(base, q):
    out = urllib.request.urlopen(f"{base}/select/logsql/query", urllib.parse.urlencode({"query": q, **WINDOW}).encode(),
                                 timeout=30).read().decode()
    return [json.loads(line) for line in out.splitlines() if line.strip()]


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 chain_link_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rules = drift.repo_rules(f.read())
    run = uuid.uuid4().hex
    with open(FIXTURE) as f:
        body = "".join(json.dumps({**json.loads(line), "check_run": run}) + "\n" for line in f if line.strip())
    params = urllib.parse.urlencode({"_time_field": "ts", "_stream_fields": "instance,service"})
    req = urllib.request.Request(f"{base}/insert/jsonline?{params}", data=body.encode(),
                                 headers={"Content-Type": "application/stream+json"})
    urllib.request.urlopen(req, timeout=30)
    time.sleep(2)
    ok = True
    for uid, want in EXPECT.items():
        rule = rules.get(uid)
        if rule is None:
            print(f"FAIL: no rule {uid} in rules.yaml")
            ok = False
            continue
        expr = next(q["model"]["expr"] for q in rule["data"] if q.get("refId") == "q")
        rows = query(base, f"check_run:{run} {expr}")
        value = int(rows[0]["value"]) if rows else 0
        chains = sorted(r.get("chain_id") for r in query(base, f"check_run:{run} {expr.split('|', 1)[0].strip()} | fields chain_id"))
        good = value == len(want) and chains == want
        ok &= good
        print(f"{uid}: {expr}\n  count {value} (expected {len(want)}); matched {chains} (expected {want}): {'ok' if good else 'WRONG'}")
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
