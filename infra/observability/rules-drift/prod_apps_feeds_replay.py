#!/usr/bin/env python3
"""Check the log rules added or widened on 2027-01-01 against VictoriaLogs itself.

- sec-ssh-authfail and sec-fail2ban-ban now cover prod-podcast and the three prod app boxes, by instance. fail2ban's bans
  are read from its own log (job:fail2ban) as well as its journal unit; an Unban or a restart's "Restore Ban" is not one.
- bathys-stage-feed-not-ok and bathys-stage-feeds-silent read the Bathys stage feeds worker's daily feed_status events
  (service bathys-feeds), pushed with the event type as _msg, beside the fieldless stdout copy Alloy tails.

The events are built here with timestamps relative to now, because the silent rule's count() if (_time:26h) is.

    docker --context dev run -d --rm --name vl-apps-check -p 127.0.0.1:19428:9428 victoriametrics/victoria-logs:v1.52.0
    VLOGS_SCRATCH_URL=http://127.0.0.1:19428 python3 prod_apps_feeds_replay.py
    docker --context dev stop vl-apps-check

Exit 0 when every rule matches as expected, 1 otherwise, 2 on usage.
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
NOW = time.time()


def ts(hours_ago):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(NOW - hours_ago * 3600))


def line(inst, msg, hours_ago=0.02, **f):
    return {"ts": ts(hours_ago), "instance": inst, "_msg": msg, **f}


F2B = "2027-01-01 15:00:00,123 fail2ban.actions        [1622]: NOTICE  [sshd] "
SSH = [line("prod-apps-2", "Invalid user admin from 203.0.113.9 port 4242", job="systemd-journal", unit="ssh.service")] * 16 \
    + [line("prod-podcast", "Failed password for root from 198.51.100.4 port 22 ssh2", job="systemd-journal", unit="ssh.service")] * 3 \
    + [line("stage-bathys", "Failed password for root from 198.51.100.4 port 22 ssh2", job="systemd-journal", unit="ssh.service")] * 5 \
    + [line("prod-apps-1", "Accepted publickey for deploy from 100.64.0.1 port 5000 ssh2", job="systemd-journal", unit="ssh.service")]
BANS = [line("prod-apps-1", F2B + "Ban 203.0.113.5", job="fail2ban"),
        line("prod-apps-1", F2B + "Unban 203.0.113.5", job="fail2ban"),
        line("prod-apps-3", F2B + "Restore Ban 198.51.100.7", job="fail2ban"),
        line("prod-podcast", "NOTICE  [sshd] Ban 192.0.2.1", job="systemd-journal", unit="fail2ban.service"),
        line("prod-apps-2", "fail2ban.jail [1631]: INFO    Jail 'sshd' uses systemd {} banaction", job="fail2ban"),
        line("stage-bathys", F2B + "Ban 203.0.113.6", job="fail2ban")]
FEEDS = lambda: [  # noqa: E731
    line("stage-bathys", "feed_status", 1, service="bathys-feeds", feed="sst", status="late", last_good_run="2027-01-02", newest_day="2027-01-01"),
    line("stage-bathys", "feed_status", 1, service="bathys-feeds", feed="temperature", status="quiet", last_good_run="2026-12-21", newest_day="2026-12-21"),
    line("stage-bathys", "feed_status", 1, service="bathys-feeds", feed="chlorophyll", status="ok", last_good_run="2027-01-03", newest_day="2027-01-02"),
    line("stage-bathys", '{"event_type": "feed_status", "feed": "sst", "status": "late"}', 1, service="bathys-feeds"),
    line("stage-bathys", "feed_status", 1, service="bathys-jobs", feed="x", status="late"),
    line("stage-cl", "feed_status", 1, service="bathys-feeds", feed="y", status="late")]


def push(base, rows, run):
    body = "".join(json.dumps({**r, "check_run": run}) + "\n" for r in rows)
    params = urllib.parse.urlencode({"_time_field": "ts", "_stream_fields": "instance,service"})
    urllib.request.urlopen(urllib.request.Request(f"{base}/insert/jsonline?{params}", data=body.encode(),
                                                  headers={"Content-Type": "application/stream+json"}), timeout=30)


def query(base, run, expr):
    window = {"start": ts(14 * 24), "end": ts(-0.1)}
    out = urllib.request.urlopen(f"{base}/select/logsql/query", urllib.parse.urlencode(
        {"query": f"check_run:{run} {expr}", **window}).encode(), timeout=30).read().decode()
    return [json.loads(x) for x in out.splitlines() if x.strip()]


def main():
    base = os.environ.get("VLOGS_SCRATCH_URL")
    if not base:
        print("usage: VLOGS_SCRATCH_URL=<a scratch VictoriaLogs> python3 prod_apps_feeds_replay.py", file=sys.stderr)
        return 2
    with open(RULES) as f:
        rules = drift.repo_rules(f.read())
    expr = {u: next(q["model"]["expr"] for q in rules[u]["data"] if q.get("refId") == "q")
            for u in ("sec-ssh-authfail", "sec-fail2ban-ban", "bathys-stage-feed-not-ok", "bathys-stage-feeds-silent")}
    silent_cases = {"recent": FEEDS() + [line("stage-bathys", "feed_status", 30, service="bathys-feeds", feed="sst", status="ok")],
                    "stale": [line("stage-bathys", "feed_status", 30, service="bathys-feeds", feed="sst", status="ok")],
                    "never": [line("stage-bathys", "feed_status", 1, service="bathys-jobs", feed="x", status="ok")]}
    runs = {k: uuid.uuid4().hex for k in ("ssh", "bans", "feeds", *silent_cases)}
    push(base, SSH, runs["ssh"])
    push(base, BANS, runs["bans"])
    push(base, FEEDS(), runs["feeds"])
    for k, rows in silent_cases.items():
        push(base, rows, runs[k])
    time.sleep(2)
    checks = [
        ("sec-ssh-authfail", {r["instance"]: int(r["value"]) for r in query(base, runs["ssh"], expr["sec-ssh-authfail"])},
         {"prod-apps-2": 16, "prod-podcast": 3}),
        ("sec-fail2ban-ban", {r["instance"]: int(r["value"]) for r in query(base, runs["bans"], expr["sec-fail2ban-ban"])},
         {"prod-apps-1": 1, "prod-podcast": 1}),
        ("bathys-stage-feed-not-ok", {(r["feed"], r["status"]): int(r["n"]) for r in query(base, runs["feeds"], expr["bathys-stage-feed-not-ok"])},
         {("sst", "late"): 1, ("temperature", "quiet"): 1}),
    ]
    for k, want in (("recent", ">=1"), ("stale", [0]), ("never", [])):
        got = [int(r["value"]) for r in query(base, runs[k], expr["bathys-stage-feeds-silent"])]
        ok = (len(got) == 1 and got[0] >= 1) if want == ">=1" else got == want
        checks.append((f"bathys-stage-feeds-silent ({k})", got, got if ok else want))
    good = True
    for uid, got, want in checks:
        ok = got == want
        good &= ok
        print(f"{uid}: {got} (expected {want}): {'ok' if ok else 'WRONG'}")
    print("PASS" if good else "FAIL")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
