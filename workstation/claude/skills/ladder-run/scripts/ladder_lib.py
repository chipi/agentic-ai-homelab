"""The pure parts of ladder-run: the list of sets, the step plan, and every decision that needs no
host, so that they can be tested without one."""

import fnmatch
import re
from pathlib import PurePosixPath

STEPS = ("check", "project", "passes", "measure", "coach", "splat", "fetch")
MEASURE_ONLY = ("check", "measure", "coach", "fetch")
ONLINE = ("idle", "busy")
PRODUCTS = {
    "cameras": "sfm/colmap",
    "dense mesh": "mesh/openmvs",
    "splat": "splat/brush",
}
ENDED = ("done", "failed", "cancelled")
REFERENCE_FLAGS = {
    "cameras": "--reference-cameras",
    "surface": "--reference-surface",
    "control_points": "--control-points",
    "control_observations": "--control-observations",
}


class Refused(Exception):
    """The run cannot start or go on; the message says why."""


def get_set(listing, name):
    for entry in listing["sets"]:
        if entry["name"] == name:
            return entry
    known = ", ".join(e["name"] for e in listing["sets"])
    raise Refused(f"'{name}' is not in the list of sets ({known})")


def with_local(listing, local):
    """The list plus the existing projects of a person's own file; they can only be measured."""
    names = {e["name"] for e in listing["sets"]}
    added = []
    for entry in local.get("sets", []):
        name = entry.get("name", "")
        if not re.fullmatch(r"[A-Za-z0-9._-]+", name) or name in names:
            raise Refused(f"the local sets file: '{name}' is taken or is not [A-Za-z0-9._-]+")
        project = (entry.get("existing") or {}).get("project")
        if not project:
            raise Refused(f"the local sets file: '{name}' needs existing.project")
        names.add(name)
        added.append({"title": project, **entry})
    return {**listing, "sets": [*listing["sets"], *added]}


def plan_steps(mode, skip=(), only=()):
    steps = MEASURE_ONLY if mode == "measure-only" else STEPS
    unknown = [s for s in (*skip, *only) if s not in STEPS]
    if unknown:
        raise Refused(f"unknown step {unknown[0]}; steps: {', '.join(STEPS)}")
    return [s for s in steps if s not in skip and (not only or s in only)]


def refuse_mode(entry, mode):
    if entry.get("unestablished"):
        raise Refused(f"{entry['name']} cannot be run: {entry['unestablished']}")
    if mode == "run" and entry.get("existing"):
        raise Refused(f"{entry['name']} is an existing project: use measure-only")


def is_photo(name, entry):
    base = PurePosixPath(name).name
    if base.startswith(".") or base.lower() in {x.lower() for x in entry.get("leave_out", [])}:
        return False
    return any(fnmatch.fnmatch(base.lower(), g.lower()) for g in entry.get("photos", []))


def disk_ok(free, need, floor_gb):
    after = (free - need) / 1e9
    said = (f"{free / 1e9:.0f} GB free, {need / 1e9:.1f} GB needed, {after:.0f} GB after; "
            f"floor {floor_gb:g} GB")
    return after >= floor_gb, said


def archive_listing_size(listing):
    """The bytes `bsdtar -tvf` lists; None when a line cannot be read."""
    total = 0
    for line in listing.splitlines():
        parts = line.split(None, 8)
        if not parts:
            continue
        if len(parts) < 9 or not parts[4].isdigit():
            return None
        total += int(parts[4])
    return total or None


def online_nodes(nodes_view):
    return [
        n
        for server in nodes_view.get("servers", [])
        if server.get("reachable")
        for n in server.get("nodes", [])
        if n.get("state") in ONLINE
    ]


def node_products(nodes_view):
    """Product -> the names of the nodes online that can make it."""
    nodes = online_nodes(nodes_view)
    return {
        product: [n.get("name", "?") for n in nodes if stage in n.get("stages", [])]
        for product, stage in PRODUCTS.items()
    }


def busy_reasons(nodes_view, activity, project_jobs=()):
    """Why passes are already running; empty when nothing is. `project_jobs` is (name, job)."""
    out = []
    for server in nodes_view.get("servers", []):
        for n in server.get("nodes", []):
            if n.get("task"):
                out.append(f"node {n.get('name', '?')} has a task")
        if server.get("queue"):
            out.append(f"{len(server['queue'])} task(s) queued on {server.get('label', 'a server')}")
    out += [f"Studio activity: {i.get('kind', '?')}" for i in activity.get("items", [])]
    out += [
        f"project {name}: job {j.get('job_id')} is {j.get('state')}"
        for name, j in project_jobs
        if j.get("state") in ("queued", "running")
    ]
    return out


def job_line(job):
    """(state, ended, the line that says where the job stands)."""
    state = job.get("state")
    parts = []
    for s in job.get("stages") or []:
        who = s.get("agent") or s.get("node")
        parts.append(f"{s.get('stage')}={s.get('state')}" + (f"@{who}" if who else ""))
    stages = " ".join(parts)
    return state, state in ENDED, f"{state} {stages}".strip()


def made_from_scratch(datasheet):
    return ((datasheet.get("provenance") or {}).get("made_by") or {}).get("from_scratch") is True


def pick_reconstructions(found, runs):
    """`found` is (folder, datasheet). The last `runs` full passes recorded as from scratch; where
    none is, the last full passes, and False to say so."""
    full = sorted(
        ((d.get("made_at", ""), str(f), f, d) for f, d in found if d.get("kind") == "full")
    )
    scratch = [f for _, _, f, d in full if made_from_scratch(d)]
    if scratch:
        return scratch[-runs:], True
    return [f for _, _, f, _ in full][-runs:], False


def ruler_command(python, rec, runs_dir, out, three, refs=None, kind=None, usage=None, frame=None):
    args = [str(python), "-m", "recon.ruler", "measure", "--reconstruction", str(rec),
            "--runs-dir", str(runs_dir), "--out", str(out), "--frame-of", str(frame or three[0])]
    for other in three:
        if str(other) != str(rec):
            args += ["--repeat", str(other)]
    if usage:
        args += ["--usage", str(usage)]
    for name, flag in REFERENCE_FLAGS.items():
        if (refs or {}).get(name):
            args += [flag, str(refs[name])]
    if refs and kind:
        args += ["--reference-kind", kind]
    return args


def compare_command(python, cards, out):
    return [str(python), "-m", "recon.ruler", "compare", "--runs", *map(str, cards), "--out", str(out)]


def coach_command(python, rec, runs_dir, out, card=None):
    args = [str(python), "-m", "recon.coach", "analyse", "--reconstruction", str(rec),
            "--runs-dir", str(runs_dir), "--out", str(out)]
    if card:
        args += ["--scorecard", str(card)]
    return args


def fetch_wanted(name):
    base = PurePosixPath(name).name
    return (base.startswith("panel") and base.endswith(".png")) or base in (
        "summary.json", "ranges.json", "ranges.txt", "coach.txt")
