#!/usr/bin/env python3
"""LLM call latency per model and stage from Langfuse -> Prometheus text (openrouter-spend.sh pushes it).

Langfuse's metrics API (GET /api/public/metrics, view "observations", Langfuse 3.225) over the generations
of a project, per (providedModelName, name), for the last 24 h, 7 days and 30 days:

  langfuse_generation_calls{project, model, stage, window}
  langfuse_generation_latency_seconds{project, model, stage, window, quantile="0.5|0.95"}

Projects and their keys: PROJECTS below; each key file is the mode-600 env file on the mini that
docs/recipes/agent-access.md section 8 lists. The Hub's Close Listening page reads podcast-prod, its stage page
closelistening-stage, and the fintel stage page fintel-stage.
"litellm-pass_through_endpoint" is left out: those are the pipeline's /tokenize token counts, not
model calls (agent-access.md, "What lands in Langfuse"). A project that fails is skipped, so
VictoriaMetrics keeps its last sample.
"""
import base64, datetime, json, os, sys, urllib.parse, urllib.request

LF = os.environ.get("LANGFUSE_URL", "http://127.0.0.1:4000")
LABELS = 'service="langfuse-latency",environment="operations"'
PROJECTS = {"podcast-prod": "~/podcast-langfuse-prod.env",
            # Close Listening's stage (ADR-0017); the Hub's Close Listening stage page reads it
            "closelistening-stage": "~/closelistening-langfuse-stage.env",
            # fintel's stage (ADR-0017); the Hub's fintel stage page reads it
            "fintel-stage": "~/fintel-langfuse-stage.env"}
WINDOWS = {"24h": 1, "7d": 7, "30d": 30}
SKIP = {"litellm-pass_through_endpoint"}


def read_env(path):
    out = {}
    with open(os.path.expanduser(path)) as f:
        for line in f:
            line = line.strip()
            if "=" in line and not line.startswith("#"):
                k, v = line.split("=", 1)
                out[k.replace("export ", "").strip()] = v.strip().strip('"').strip("'")
    return out


def query(days, now):
    to = now.strftime("%Y-%m-%dT%H:%M:%SZ")
    frm = (now - datetime.timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"view": "observations",
            "metrics": [{"measure": "count", "aggregation": "count"},
                        {"measure": "latency", "aggregation": "p50"},
                        {"measure": "latency", "aggregation": "p95"}],
            "dimensions": [{"field": "providedModelName"}, {"field": "name"}],
            "filters": [{"column": "type", "operator": "=", "value": "GENERATION", "type": "string"}],
            "fromTimestamp": frm, "toTimestamp": to}


def esc(s):
    return str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


def lines(project, window, rows):
    """Prometheus lines for one project and window from the metrics API's data rows (latency in ms)."""
    out = []
    for r in rows:
        stage, model = r.get("name") or "", r.get("providedModelName") or ""
        if stage in SKIP or not model:
            continue
        lab = 'project="%s",model="%s",stage="%s",window="%s",%s' % (esc(project), esc(model), esc(stage), window, LABELS)
        out.append("langfuse_generation_calls{%s} %d" % (lab, int(r.get("count_count") or 0)))
        for q, f in (("0.5", "p50_latency"), ("0.95", "p95_latency")):
            if r.get(f) is not None:
                out.append('langfuse_generation_latency_seconds{%s,quantile="%s"} %.3f' % (lab, q, float(r[f]) / 1000))
    return out


def fetch(project, keyfile, days, now):
    env = read_env(keyfile)
    auth = base64.b64encode(("%s:%s" % (env["LANGFUSE_PUBLIC_KEY"], env["LANGFUSE_SECRET_KEY"])).encode()).decode()
    url = LF + "/api/public/metrics?" + urllib.parse.urlencode({"query": json.dumps(query(days, now))})
    req = urllib.request.Request(url, headers={"Authorization": "Basic " + auth})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)["data"]


def backfill(step_min=10):
    """The samples the live loop would have written, one per step_min, timestamped (ms) for
    /api/v1/import/prometheus: each window over its own length back, the span the Hub's "p95 before"
    reads (b - len). Langfuse holds podcast-prod generations from early October 2026."""
    end = datetime.datetime.now(datetime.timezone.utc).replace(second=0, microsecond=0)
    for project, keyfile in PROJECTS.items():
        for window, days in WINDOWS.items():
            t = end - datetime.timedelta(days=days)
            while t < end:
                try:
                    ms = int(t.timestamp() * 1000)
                    for line in lines(project, window, fetch(project, keyfile, days, t)):
                        print("%s %d" % (line, ms))
                except Exception as e:
                    print("langfuse-latency: backfill %s %s %s: %s" % (project, window, t.isoformat(), type(e).__name__), file=sys.stderr)
                t += datetime.timedelta(minutes=step_min)


def main():
    if sys.argv[1:2] == ["--backfill"]:
        return backfill()
    now = datetime.datetime.now(datetime.timezone.utc)
    out = []
    for project, keyfile in PROJECTS.items():
        for window, days in WINDOWS.items():
            try:
                out += lines(project, window, fetch(project, keyfile, days, now))
            except Exception as e:  # one project or window failing keeps the others
                print("langfuse-latency: %s %s: %s" % (project, window, type(e).__name__), file=sys.stderr)
    print("\n".join(out))


if __name__ == "__main__":
    main()
