#!/usr/bin/env python3
"""Disk usage by directory, two levels under fixed roots, pushed to VictoriaMetrics.

flotilla RFC-0018 step 2 (operator, 2026-12-02): a disk case needs to say which directory grew, and on
2026-12-02 finding that by hand took a dozen commands (the X3's root disk lost 320 GB in 5 days to
/work/closelistening/snapshots). On btrfs most of the big trees are reflink copies, so plain du counts
shared extents once per copy (1,271 GB for that folder against 464 GB exclusive); this reads
`btrfs filesystem du`, which gives both. Even exclusive overstates what a delete frees: 85 deletes worth
405 GB exclusive freed 94 GB the same day, cause not found.

    host_dir_bytes{box,root,dir,kind="total"|"exclusive"}   the top --top dirs per root by total, and by exclusive
    host_dir_scan_seconds{box,root}                          how long the root's pass took
    host_dir_scan_complete{box,root}                         0 when it hit --timeout (the series above are then partial)
    host_dir_scan_timestamp{box,root}                        when

Runs as the user: directories it cannot read count as far as it can read them.

    dir-usage.py --box x3 --root /work --root /home/marko [--top 20] [--timeout 1800] [--push URL]
"""
import argparse
import os
import subprocess
import sys
import time
import urllib.request


def dirs_two_down(root):
    out = []
    try:
        firsts = [e for e in os.scandir(root) if e.is_dir(follow_symlinks=False)]
    except OSError:
        return out
    for f in firsts:
        try:
            out += [e.path for e in os.scandir(f.path) if e.is_dir(follow_symlinks=False)]
        except OSError:
            out.append(f.path)
    return sorted(out)


def scan(paths, deadline):
    """{path: (total, exclusive)} from btrfs filesystem du; stops at the deadline."""
    sizes = {}
    for i in range(0, len(paths), 50):
        left = deadline - time.time()
        if left <= 0:
            return sizes, False
        try:
            r = subprocess.run(["btrfs", "filesystem", "du", "-s", "--raw", *paths[i:i + 50]],
                               capture_output=True, text=True, timeout=left)
        except subprocess.TimeoutExpired:
            return sizes, False
        for line in r.stdout.splitlines()[1:]:
            parts = line.split(None, 3)
            if len(parts) == 4 and parts[0].isdigit() and parts[1].isdigit():
                sizes[parts[3]] = (int(parts[0]), int(parts[1]))
    return sizes, True


def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--box", required=True)
    ap.add_argument("--root", action="append", required=True)
    ap.add_argument("--top", type=int, default=20)
    ap.add_argument("--timeout", type=int, default=1800)
    ap.add_argument("--push")
    a = ap.parse_args()
    lines = []
    for root in a.root:
        start = time.time()
        sizes, complete = scan(dirs_two_down(root), start + a.timeout)
        took = time.time() - start
        keep = set(sorted(sizes, key=lambda p: sizes[p][0], reverse=True)[:a.top])
        keep |= set(sorted(sizes, key=lambda p: sizes[p][1], reverse=True)[:a.top])
        lab = 'box="%s",root="%s"' % (esc(a.box), esc(root))
        for p in sorted(keep):
            t, x = sizes[p]
            lines.append('host_dir_bytes{%s,dir="%s",kind="total"} %d' % (lab, esc(p), t))
            lines.append('host_dir_bytes{%s,dir="%s",kind="exclusive"} %d' % (lab, esc(p), x))
        lines.append("host_dir_scan_seconds{%s} %.0f" % (lab, took))
        lines.append("host_dir_scan_complete{%s} %d" % (lab, complete))
        lines.append("host_dir_scan_timestamp{%s} %d" % (lab, time.time()))
    body = "\n".join(lines) + "\n"
    if not a.push:
        sys.stdout.write(body)
        return
    try:
        urllib.request.urlopen(urllib.request.Request(a.push, data=body.encode()), timeout=15)
    except OSError as e:
        print("dir-usage: push to %s failed: %s" % (a.push, e), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
