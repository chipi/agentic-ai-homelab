#!/usr/bin/env python3
"""Is lean-ctx useful? The same numbers for any window of Claude Code sessions, so the governor setup
(2026-12-19) is judged against the three months before it by one method (docs/wip/lean-ctx-usefulness-2026-12-19.md).

A session counts in a window when it STARTED inside it: a session keeps the hooks it started with. A subagent runs
with its parent's hooks, so it is dated by its parent session's start.

    python3 docs/wip/lean_ctx_measure.py --since 2026-09-19T07:14 --until 2026-12-19T07:14   # baseline
    python3 docs/wip/lean_ctx_measure.py --since 2026-12-19T07:14                            # governor

Read-only over ~/.claude/projects (or --root). Tokens are chars/4.
"""
import argparse
import collections
import glob
import json
import os
import re
import statistics
from multiprocessing import Pool

REFUSED = re.compile(r"\[BLOCKED[ —-]|lean-ctx: command blocked|denied by lean-ctx|lean-ctx refused|refusing to write through a symlink")
KILLED = re.compile(r"lean-ctx: killed after")
STUB = re.compile(r"\[unchanged (\d+)L")
OUTLINE = re.compile(r"\[outline (?:\d+-\d+ of )?(\d+)L")
NUDGE = "[lean-ctx nudge]"


def text_of(c):
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return "\n".join(text_of(b.get("content")) if b.get("type") == "tool_result" else b.get("text", "")
                         for b in c if isinstance(b, dict))
    return ""


def first_ts(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if '"timestamp"' in line:
                    try:
                        ts = json.loads(line).get("timestamp")
                    except ValueError:
                        continue
                    if ts:
                        return ts
    except OSError:
        return None
    return None


def one(path):
    r = {"sub": "/subagents/" in path, "start": None, "days": set(), "calls": 0, "result_chars": 0,
         "refused": 0, "killed": 0, "stubs": 0, "stub_lines": 0, "outlines": 0, "outline_lines": 0,
         "nudges": 0, "ctx": [], "mcp_lc": 0}
    seen = set()
    try:
        fh = open(path, encoding="utf-8", errors="replace")
    except OSError:
        return None
    with fh:
        for line in fh:
            try:
                e = json.loads(line)
            except ValueError:
                continue
            ts = e.get("timestamp")
            if ts:
                r["start"] = r["start"] or ts
                r["days"].add(ts[:10])
            m = e.get("message") or {}
            if e.get("type") == "assistant":
                for b in m.get("content") or []:
                    if isinstance(b, dict) and b.get("type") == "tool_use" and b.get("name", "").startswith("mcp__lean-ctx__"):
                        r["mcp_lc"] += 1
                u, rid = m.get("usage") or {}, e.get("requestId") or m.get("id")
                if u and rid not in seen:
                    seen.add(rid)
                    r["ctx"].append(sum(u.get(k) or 0 for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")))
            elif e.get("type") == "user" and isinstance(m.get("content"), list):
                for b in m["content"]:
                    if not (isinstance(b, dict) and b.get("type") == "tool_result"):
                        continue
                    s = text_of(b.get("content"))
                    r["calls"] += 1
                    r["result_chars"] += len(s)
                    head = s[:400]
                    r["refused"] += bool(REFUSED.search(head))
                    r["killed"] += bool(KILLED.search(s))
                    if (mm := STUB.search(head)):
                        r["stubs"] += 1
                        r["stub_lines"] += int(mm.group(1))
                    if (mm := OUTLINE.search(head)):
                        r["outlines"] += 1
                        r["outline_lines"] += int(mm.group(1))
                    r["nudges"] += NUDGE in s
    if not r["ctx"]:
        return None
    r["days"] = sorted(r["days"])
    if r["sub"]:
        r["start"] = first_ts(path.split("/subagents/")[0] + ".jsonl") or r["start"]
    return r


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", required=True, help="UTC, e.g. 2026-12-19T07:14")
    ap.add_argument("--until", default="9999")
    ap.add_argument("--root", default=os.path.expanduser("~/.claude/projects"))
    a = ap.parse_args()
    files = glob.glob(f"{a.root}/**/*.jsonl", recursive=True)
    with Pool(max(2, (os.cpu_count() or 4) // 2)) as p:
        rows = [r for r in p.imap_unordered(one, files, chunksize=8) if r and r["start"] and a.since <= r["start"] < a.until]
    main_rows = [r for r in rows if not r["sub"]]
    days = {d for r in rows for d in r["days"]}
    s = collections.Counter()
    for r in rows:
        for k in ("calls", "result_chars", "refused", "killed", "stubs", "stub_lines", "outlines", "outline_lines", "nudges", "mcp_lc"):
            s[k] += r[k]
    nd = max(len(days), 1)
    print(f"window {a.since} .. {a.until}: sessions {len(rows)} ({len(main_rows)} main), active days {len(days)}")
    print(f"tool results {s['calls']:,} ({s['result_chars'] / 4e6:.1f}M tok); lean-ctx MCP calls {s['mcp_lc']:,}")
    print(f"refused by lean-ctx  {s['refused']:,}  ({s['refused'] / nd:.1f} per active day, {s['refused'] / max(s['calls'], 1):.2%} of tool results)")
    print(f"killed by lean-ctx   {s['killed']:,}")
    print(f"unchanged stubs      {s['stubs']:,} (covering {s['stub_lines']:,} file lines not re-sent)")
    print(f"outlines             {s['outlines']:,} (of files totalling {s['outline_lines']:,} lines)")
    print(f"nudges               {s['nudges']:,}")
    big = [r for r in main_rows if r["calls"] >= 20]
    if big:
        print(f"main sessions with >=20 tool calls: {len(big)}; median peak context {statistics.median(max(r['ctx']) for r in big):,.0f} tok, "
              f"median tok per tool result {statistics.median(r['result_chars'] / 4 / r['calls'] for r in big):,.0f}")


if __name__ == "__main__":
    main()
