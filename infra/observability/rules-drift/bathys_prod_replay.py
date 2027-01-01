#!/usr/bin/env python3
"""Check Bathys prod's log rules (2027-01-01) against VictoriaLogs itself.

- bathys-prod-feed-not-ok and bathys-prod-feeds-silent: the prod feeds worker's daily feed_status events (instance
  prod-apps-1, service bathys-feeds); the stage's events must not count.
- bathys-prod-deploy-failed: chipi/infra's deploy-bathys-prod runs (the ci-ops-poller's event_type:ci_run lines); a
  stage failure, a success and a cancelled run are not prod failures.

The events are built here with timestamps relative to now, because the silent rule's count() if (_time:26h) is.

    docker --context dev run -d --rm --name vl-bathys-check -p 127.0.0.1:19428:9428 victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 bathys_prod_replay.py
    docker --context dev stop vl-bathys-check

Exit 0 when every rule matches as expected, 1 otherwise, 2 on usage.
"""
import os
import sys
import time
import uuid

import drift
from prod_apps_feeds_replay import RULES, line, push, query


def feed(inst, name, status, hours_ago=1, service="bathys-feeds"):
    return line(inst, "feed_status", hours_ago, service=service, feed=name, status=status,
                last_good_run="2027-01-01", newest_day="2027-01-01")


FEEDS = lambda: [  # noqa: E731
    feed("prod-apps-1", "items", "late"),
    feed("prod-apps-1", "temperature", "quiet"),
    feed("prod-apps-1", "sea-ice", "ok"),
    line("prod-apps-1", '{"event_type": "feed_status", "feed": "items", "status": "late"}', 1, service="bathys-feeds"),
    feed("stage-bathys", "atlas", "late"),
    feed("prod-apps-1", "x", "late", service="bathys-jobs")]


def run(workflow, status, run_id):
    return line("homelab", "ci_run", 0.2, event_type="ci_run", repo="chipi/infra", workflow=workflow, status=status, run_id=run_id)


DEPLOYS = [run("deploy-bathys-prod deploy fd4b7a90d02f defeac4 9b3b06c", "failure", "101"),
           run("deploy-bathys-prod deploy fd4b7a90d02f defeac4 9b3b06c", "success", "102"),
           run("deploy-bathys-prod restore   ", "cancelled", "103"),
           run("deploy-bathys-stage deploy 7df06e7 defeac4 9b3b06c", "failure", "104"),
           run("deploy-bathys-production-drill x", "failure", "105")]


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 bathys_prod_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rules = drift.repo_rules(f.read())
    uids = ("bathys-prod-feed-not-ok", "bathys-prod-feeds-silent", "bathys-prod-deploy-failed")
    missing = [u for u in uids if u not in rules]
    if missing:
        print("missing rules:", missing)
        print("FAIL")
        return 1
    expr = {u: next(q["model"]["expr"] for q in rules[u]["data"] if q.get("refId") == "q") for u in uids}
    silent_cases = {"recent": FEEDS() + [feed("prod-apps-1", "items", "ok", 30)],
                    "stale": [feed("prod-apps-1", "items", "ok", 30)],
                    "stage-only": [feed("stage-bathys", "items", "ok", 1)],
                    "never": [feed("prod-apps-1", "x", "ok", 1, service="bathys-jobs")]}
    runs = {k: uuid.uuid4().hex for k in ("feeds", "deploys", *silent_cases)}
    push(base, FEEDS(), runs["feeds"])
    push(base, DEPLOYS, runs["deploys"])
    for k, rows in silent_cases.items():
        push(base, rows, runs[k])
    time.sleep(2)
    checks = [
        ("bathys-prod-feed-not-ok", {(r["feed"], r["status"]): int(r["n"]) for r in query(base, runs["feeds"], expr["bathys-prod-feed-not-ok"])},
         {("items", "late"): 1, ("temperature", "quiet"): 1}),
        ("bathys-prod-deploy-failed", {r["run_id"]: int(r["n"]) for r in query(base, runs["deploys"], expr["bathys-prod-deploy-failed"])},
         {"101": 1}),
    ]
    for k, want in (("recent", ">=1"), ("stale", [0]), ("stage-only", []), ("never", [])):
        got = [int(r["value"]) for r in query(base, runs[k], expr["bathys-prod-feeds-silent"])]
        ok = (len(got) == 1 and got[0] >= 1) if want == ">=1" else got == want
        checks.append((f"bathys-prod-feeds-silent ({k})", got, got if ok else want))
    good = True
    for uid, got, want in checks:
        ok = got == want
        good &= ok
        print(f"{uid}: {got} (expected {want}): {'ok' if ok else 'WRONG'}")
    print("PASS" if good else "FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
