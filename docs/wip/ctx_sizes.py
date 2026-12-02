"""Context size per main-session request on this machine since the 500000 window (2026-11-22).

Context = input_tokens + cache_read_input_tokens + cache_creation_input_tokens of each assistant
message. One API request can appear as several transcript lines (one per content block) with the same
message id: counted once. Subagent transcripts (isSidechain or under subagents/) are left out.
"""
import glob, json, os, sys
from collections import defaultdict

SINCE = sys.argv[1] if len(sys.argv) > 1 else "2026-11-22T12:00:00"
seen, sizes, per_session = set(), [], defaultdict(int)
for p in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
    try:
        f = open(p)
    except OSError:
        continue
    with f:
        for line in f:
            if '"usage"' not in line:
                continue
            try:
                r = json.loads(line)
            except ValueError:
                continue
            if r.get("type") != "assistant" or r.get("isSidechain") or r.get("timestamp", "") < SINCE:
                continue
            m = r.get("message") or {}
            mid, u = m.get("id"), m.get("usage") or {}
            if not mid or mid in seen:
                continue
            seen.add(mid)
            c = u.get("input_tokens", 0) + u.get("cache_read_input_tokens", 0) + u.get("cache_creation_input_tokens", 0)
            if c:
                sizes.append(c)
                per_session[r.get("sessionId")] = max(per_session[r.get("sessionId")], c)

sizes.sort()
n, tot = len(sizes), sum(sizes)
pct = lambda q: sizes[min(n - 1, int(q * n))]
print(f"requests {n}, sessions {len(per_session)}, since {SINCE}")
print("context p50 {:,}  p90 {:,}  p99 {:,}  max {:,}".format(pct(.5), pct(.9), pct(.99), sizes[-1]))
for t in (150_000, 200_000, 250_000, 300_000, 400_000):
    above = [s for s in sizes if s > t]
    print(f"  > {t:>7,}: {len(above)/n:6.1%} of requests, {sum(above)/tot:6.1%} of input tokens; "
          f"tokens above the line {sum(s - t for s in above)/tot:6.1%}")
peaks = sorted(per_session.values())
print("sessions whose peak passed 300k: {} of {}".format(sum(p > 300_000 for p in peaks), len(peaks)))
