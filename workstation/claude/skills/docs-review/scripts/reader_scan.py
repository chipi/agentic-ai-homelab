#!/usr/bin/env python3
"""Scan Markdown docs for what an outside reader should never meet.

Prints `path:line: kind: text` per finding; exit 0 clean, 1 findings, 2 usage error.
The findings are a net, not a verdict: the docs-quality skill says how to judge each kind.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

# "Operator" is often a real role in product docs, so only its decision-history uses count.
PROVENANCE = re.compile(
    r"claude\.ai/code|Claude-Session|\b(database|ingestion|player|infra|eval|public|prod) sessions?\b"
    r"|\brun ?sheet\b|\brehears(al|e)\b|\bbatch[ -]?\d\b|\bitem \d+\b|\bhandover\b"
    r"|\(the operator,|\bby the operator\b|\bthe operator(['’]s)? (said|decided|ruled|asked|chose|accepted"
    r"|wants|go|call|ruling|answer|word)\b",
    re.IGNORECASE,
)
PLACEHOLDER = re.compile(r"\b(TODO|TBD|FIXME)\b|lorem ipsum")
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
HEADING = re.compile(r"^(#{1,6})\s")
FENCE = re.compile(r"^\s*(```|~~~)")


def markdown_files(paths: list[str]) -> list[Path]:
    out: list[Path] = []
    for p in map(Path, paths):
        if p.is_dir():
            out.extend(sorted(p.rglob("*.md")))
        elif p.suffix.lower() == ".md":
            out.append(p)
    return out


def in_wip(path: Path) -> bool:
    return "wip" in path.parts


def scan(path: Path, public: bool, deny: list[re.Pattern[str]]) -> list[str]:
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError as exc:
        return [f"{path}:0: unreadable: {exc}"]
    found: list[str] = []
    in_fence = False
    saw_h1 = False
    last_level = 0
    first_heading_seen = False
    for no, line in enumerate(lines, 1):
        if FENCE.match(line):
            in_fence = not in_fence
            continue
        heading = None if in_fence else HEADING.match(line)
        if heading:
            level = len(heading.group(1))
            if level == 1:
                saw_h1 = True
            elif not first_heading_seen and not saw_h1:
                found.append(f"{path}:{no}: no-h1: first heading is level {level}")
            if last_level and level > last_level + 1:
                found.append(f"{path}:{no}: heading-jump: h{last_level} to h{level}")
            last_level = level
            first_heading_seen = True
        for target in LINK.findall(line):
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            bare = target.split("#", 1)[0]
            if not bare:
                continue
            if "docs/wip" in bare or ("/wip/" in f"/{bare}" and not in_wip(path)):
                found.append(f"{path}:{no}: wip-link: {target}")
            if not (path.parent / bare).exists():
                found.append(f"{path}:{no}: dead-link: {target}")
        if in_fence:
            continue
        if PLACEHOLDER.search(line):
            found.append(f"{path}:{no}: placeholder: {line.strip()[:120]}")
        if public and PROVENANCE.search(line):
            found.append(f"{path}:{no}: provenance: {line.strip()[:120]}")
        for pat in deny:
            if pat.search(line):
                found.append(f"{path}:{no}: deny: {pat.pattern}: {line.strip()[:120]}")
    if lines and not first_heading_seen:
        found.append(f"{path}:1: no-h1: no heading at all")
    return found


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("paths", nargs="+", help="Markdown files or directories")
    ap.add_argument("--public", action="store_true", help="apply the outside-reader provenance checks")
    ap.add_argument("--deny", action="append", default=[], help="a name that must not appear (regex, case-insensitive); repeatable")
    ap.add_argument("--include-wip", action="store_true", help="also scan docs/wip (skipped by default)")
    args = ap.parse_args()
    files = markdown_files(args.paths)
    if not args.include_wip:
        files = [f for f in files if not in_wip(f)]
    if not files:
        print("no Markdown files found", file=sys.stderr)
        return 2
    deny = [re.compile(d, re.IGNORECASE) for d in args.deny]
    findings = [f for path in files for f in scan(path, args.public, deny)]
    for f in findings:
        print(f)
    kinds: dict[str, int] = {}
    for f in findings:
        kind = f.split(": ", 2)[1] if ": " in f else "?"
        kinds[kind] = kinds.get(kind, 0) + 1
    summary = ", ".join(f"{k} {v}" for k, v in sorted(kinds.items())) or "none"
    print(f"SCANNED {len(files)} file(s); findings: {summary}")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
