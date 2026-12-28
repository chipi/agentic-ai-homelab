#!/usr/bin/env python3
"""ladder.py: run one test set through the ladder on the host of the Recce Studio. See ../SKILL.md.

  ladder.py run SET --out DIR           check, project, passes, measure, coach, splat, fetch
  ladder.py measure-only SET --out DIR  check, measure, coach, fetch, on an existing project
  ladder.py check SET                   the check alone; changes nothing
  ladder.py status SET | watch SET      the job's log once | until it ends
  ladder.py fetch SET --out DIR         copy the results back again
  ladder.py list                        the sets
  --dry-run                             print what would be done; nothing is contacted
"""

import argparse
import base64
import io
import json
import os
import subprocess
import sys
import tarfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True

import ladder_host as host_side  # noqa: E402
import ladder_lib as lib  # noqa: E402

SKILLS = HERE.parent.parent
HOST_RUN = SKILLS / "host-run" / "scripts" / "run.sh"
LONG_JOB = SKILLS / "long-job" / "scripts" / "long-job.sh"
SETS = HERE.parent / "sets.json"

SAYS = {
    "check": "ask the Studio, server and nodes; look for the files, free disk (floor {min_free_gb} GB)"
             " and running passes",
    "project": "open the catalog '{catalog}' (the one open before is opened again at the end), create or"
               " reuse the project '{title}', unpack and import the photographs",
    "passes": "run {runs} full passes from scratch, one after another; each finished one is measured on"
              " its own while the next runs",
    "measure": "ruler on each reconstruction against the others with Recce at {at} in a detached worktree"
               " ({reference}), then compare",
    "coach": "coach on the first of them with its scorecard",
    "splat": "add a splat to the last finished pass",
    "fetch": "copy panels, scorecard summaries, ranges and the coach's text to {out}",
}


def parser():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("mode", choices=["run", "measure-only", "check", "status", "watch", "fetch", "list"])
    ap.add_argument("set", nargs="?")
    env = os.environ.get
    ap.add_argument("--host", default=env("LADDER_HOST"), help="the ladder host's ssh name ($LADDER_HOST)")
    ap.add_argument("--work", default=env("LADDER_WORK"),
                    help="a folder on the host for jobs, worktrees, results ($LADDER_WORK)")
    ap.add_argument("--recce-repo", default=env("LADDER_RECCE_REPO"),
                    help="the Recce checkout on the host ($LADDER_RECCE_REPO)")
    ap.add_argument("--out", type=Path, help="local folder for the results")
    ap.add_argument("--data-dir", default=env("LADDER_DATA_DIR"),
                    help="data root on the host; default the host's $RECCE_DATA_DIR, else ~/.cache/recce")
    ap.add_argument("--imports-dir",
                    help="where sets are unpacked on the host; default ~/Recce/imports/testsets")
    ap.add_argument("--python", help="the host's Recce Python; default <repo>/.venv/bin/python")
    ap.add_argument("--studio-url", default=env("LADDER_STUDIO_URL", "http://127.0.0.1:8710"),
                    help="as seen from the host")
    ap.add_argument("--token-file",
                    help="on the host; default $RECCE_STUDIO_TOKEN there, else the Studio home's token")
    ap.add_argument("--server-dir", help="the server's data folder on the host, for the cost figures")
    ap.add_argument("--project-dir", help="the project's folder on the host, when it cannot be found by name")
    ap.add_argument("--recs", nargs="+", help="reconstruction ids to measure instead of the chosen ones")
    ap.add_argument("--at", help="Recce commit to measure with; default the host checkout's origin/main")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--min-free-gb", type=float, default=200)
    ap.add_argument("--skip", action="append", default=[], metavar="STEP")
    ap.add_argument("--only", action="append", default=[], metavar="STEP")
    ap.add_argument("--fresh", action="store_true", help="forget the recorded passes and splat; run new ones")
    ap.add_argument("--beside", action="store_true", help="start although something else is running")
    ap.add_argument("--no-wait", action="store_true", help="start the job and return")
    ap.add_argument("--poll", type=float, default=30, help="seconds between looks")
    ap.add_argument("--dry-run", action="store_true")
    return ap


def payload(a, entry, action, mode, steps, **extra):
    opts = {
        "work": a.work, "repo": a.recce_repo, "data": a.data_dir, "imports": a.imports_dir, "python": a.python,
        "studio_url": a.studio_url, "token_file": a.token_file, "server_dir": a.server_dir,
        "project_dir": a.project_dir, "recs": a.recs, "at": a.at, "runs": a.runs, "min_free_gb": a.min_free_gb,
        "fresh": a.fresh, "beside": a.beside, "poll": a.poll, **extra,
    }
    return {"action": action, "mode": mode, "steps": steps, "set": entry, "opts": opts}


def bootstrap(load):
    """One Python file that holds the host side and its arguments; `check`, `log` and `fetch` run
    from memory."""
    sources = {n: (HERE / n).read_text() for n in ("ladder_lib.py", "ladder_host.py")}
    sources["long-job.sh"] = LONG_JOB.read_text()
    return (
        "import json, sys, types\n"
        f"SOURCES = json.loads({json.dumps(json.dumps(sources))})\n"
        f"PAYLOAD = json.loads({json.dumps(json.dumps(load))})\n"
        "sys.dont_write_bytecode = True\n"
        "for name in ('ladder_lib', 'ladder_host'):\n"
        "    module = sys.modules[name] = types.ModuleType(name)\n"
        "    exec(compile(SOURCES[name + '.py'], name, 'exec'), module.__dict__)\n"
        "sys.exit(sys.modules['ladder_host'].remote(PAYLOAD, SOURCES))\n"
    )


def send(a, load, stage):
    """Runs the host side through host-run; returns (exit code, its output)."""
    stage.mkdir(parents=True, exist_ok=True)
    script = stage / f"{load['set']['name']}-{load['action']}-{os.getpid()}.py"
    script.write_text(bootstrap(load))
    runner = os.environ.get("LADDER_HOST_RUN", str(HOST_RUN))
    try:
        p = subprocess.run(["bash", runner, a.host, str(script)], capture_output=True, text=True)
        transport = "host-run"
        if p.returncode == 2 and "host-run: unknown host" in p.stderr:
            # host-run knows a fixed list of hosts; any other ssh name gets the script on stdin.
            transport = f"plain ssh (host-run does not know '{a.host}')"
            p = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                                a.host, "python3", "-"],
                               input=script.read_text(), capture_output=True, text=True)
    finally:
        script.unlink(missing_ok=True)
    if not getattr(a, "transport_said", False):
        print("transport:", transport, flush=True)
        a.transport_said = True
    if p.stderr:
        print(p.stderr, end="", file=sys.stderr, flush=True)
    return p.returncode, p.stdout


def show(text):
    for line in text.splitlines():
        print("host|", line, flush=True)


def follow(a, entry, stage, once=False):
    seen, silent = 0, 0
    while True:
        rc, out = send(a, payload(a, entry, "log", "run", [], log_from=seen, status=once), stage)
        lines = out.splitlines()
        if rc or not lines or not lines[-1].startswith("@@STATE "):
            silent += 1
            print(f"{time.strftime('%H:%M:%S')} the host did not answer (exit {rc}), try {silent}", flush=True)
            if once or silent >= 40:
                return 3
            time.sleep(a.poll)
            continue
        silent = 0
        _, state, count = lines[-1].split()
        show("\n".join(lines[:-1]))
        seen = int(count)
        if state.startswith("EXIT="):
            code = state.split("=", 1)[1]
            return int(code) if code.isdigit() else 1
        if state in ("dead", "unknown"):
            why = ": no EXIT= line, so it was killed or crashed" if state == "dead" else ""
            print(f"the job of this set is {state}{why}", flush=True)
            return 1
        if once:
            print("the job is running", flush=True)
            return 0
        time.sleep(a.poll)


def extract(text, out):
    lines = text.splitlines()
    begin, end = lines.index(host_side.FETCH_BEGIN), lines.index(host_side.FETCH_END)
    blob = base64.b64decode("".join(lines[begin + 1 : end]))
    written = []
    with tarfile.open(fileobj=io.BytesIO(blob), mode="r:gz") as tar:
        for member in tar.getmembers():
            path = Path(member.name)
            if not member.isfile() or path.is_absolute() or ".." in path.parts:
                continue
            target = out / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(tar.extractfile(member).read())
            written.append(target)
    return written


def fetch(a, entry, stage):
    rc, text = send(a, payload(a, entry, "fetch", "run", []), stage)
    if rc or host_side.FETCH_BEGIN not in text:
        show(text)
        return rc or 1
    written = extract(text, a.out.resolve())
    for path in written:
        print("fetched", path, flush=True)
    if not written:
        print("nothing to fetch", flush=True)
    return 0 if written else 1


def dry_run(a, entry, mode, steps):
    said = {
        "catalog": (entry.get("existing") or {}).get("catalog") or "Test sets",
        "title": entry["title"], "runs": a.runs, "min_free_gb": f"{a.min_free_gb:g}",
        "at": a.at or "origin/main", "out": a.out or "<--out>",
        "reference": "with its reference" if entry.get("reference") else "no reference",
    }
    print(f"dry run: {entry['name']} ({mode}) on {a.host or '<--host>'}; nothing is contacted")
    for step in steps:
        says = SAYS[step]
        if step == "check" and mode == "measure-only":
            says = "ask the Studio; look for the project and the reference files"
        print(f"  {step}: {says.format(**said)}")
    if entry.get("not_checked"):
        print("  not checked in the list:", "; ".join(entry["not_checked"]))


def run(a):
    listing = json.loads(SETS.read_text())
    if own := os.environ.get("LADDER_SETS_FILE"):
        listing = lib.with_local(listing, json.loads(Path(own).expanduser().read_text()))
    if a.mode == "list":
        for e in listing["sets"]:
            kind = "cannot run" if e.get("unestablished") else "measure-only" if e.get("existing") else "run"
            print(f"{e['name']:<22} {kind:<13} {e['title']}")
        return 0
    if not a.set:
        raise lib.Refused("give a set's name (ladder.py list)")
    entry = lib.get_set(listing, a.set)
    mode = "measure-only" if a.mode == "measure-only" or (a.mode != "run" and entry.get("existing")) else "run"
    lib.refuse_mode(entry, mode)
    steps = lib.plan_steps(mode, a.skip, a.only)
    if a.mode == "check":
        steps = ["check"]
    if a.runs < 1:
        raise lib.Refused("--runs must be at least 1")
    if a.dry_run:
        dry_run(a, entry, mode, ["fetch"] if a.mode == "fetch" else steps)
        return 0
    missing = [f for f, v in (("--host", a.host), ("--work", a.work)) if not v]
    if a.mode in ("run", "measure-only") and {"measure", "coach"} & set(steps) and not a.recce_repo:
        missing.append("--recce-repo")
    if (a.mode == "fetch" or (a.mode in ("run", "measure-only") and "fetch" in steps)) and not a.out:
        missing.append("--out")
    if missing:
        raise lib.Refused("missing " + ", ".join(missing))
    local = os.environ.get("LADDER_LOCAL_DIR")
    if not local and not a.out:
        raise lib.Refused("give --out or set LADDER_LOCAL_DIR: the script sent to the host is written there")
    stage = Path(local) if local else a.out / ".stage"
    if a.mode == "check":
        rc, out = send(a, payload(a, entry, "check", mode, lib.plan_steps(mode, a.skip, a.only)), stage)
        show(out)
        return rc
    if a.mode in ("status", "watch"):
        return follow(a, entry, stage, once=a.mode == "status")
    if a.mode == "fetch":
        return fetch(a, entry, stage)
    work_steps = [s for s in steps if s != "fetch"]
    code = 0
    if work_steps:
        rc, out = send(a, payload(a, entry, "start", mode, work_steps), stage)
        show(out)
        if rc:
            return rc
        if a.no_wait:
            print(f"started; follow with: ladder.py watch {a.set}", flush=True)
            return 0
        code = follow(a, entry, stage)
        if code == 3:
            return 3
        if code == 2:
            print("the run stopped early: what is fetched below is what finished steps left", flush=True)
    if "fetch" in steps:
        got = fetch(a, entry, stage)
        code = code or got
    return code


def main(argv=None):
    a = parser().parse_args(argv)
    try:
        code = run(a)
    except lib.Refused as exc:
        print("REFUSED:", exc, flush=True)
        code = 2
    except (OSError, ValueError, tarfile.TarError) as exc:
        print(f"ERROR: {type(exc).__name__}: {exc}", flush=True)
        code = 1
    print(f"EXIT={code}", flush=True)
    return code


if __name__ == "__main__":
    sys.exit(main())
