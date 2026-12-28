"""What runs on the ladder host. `ladder.py` sends it there; it is not run by hand.

The actions `check`, `log` and `fetch` write nothing. `start` checks, then puts the code under the
work folder and starts `job` there, detached by long-job."""

import base64
import io
import json
import os
import shutil
import signal
import sqlite3
import subprocess
import sys
import tarfile
import time
import urllib.error
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import ladder_lib as lib

LOCK = "ladder"
FETCH_BEGIN, FETCH_END = "-----LADDER-FETCH-BEGIN-----", "-----LADDER-FETCH-END-----"
PASS_LIMIT_S, SPLAT_LIMIT_S, SILENT_LIMIT_S = 6 * 3600, 4 * 3600, 30 * 60


def say(*a):
    print(" ".join(map(str, (time.strftime("%Y-%m-%d %H:%M:%S"), *a))) + "\n", end="", flush=True)


def expand(path):
    return Path(os.path.expandvars(path)).expanduser()


def alive(pid):
    try:
        os.kill(pid, 0)
    except PermissionError:
        return True
    except OSError:
        return False
    return True


def read_json(path, default=None):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError):
        return {} if default is None else default


def existing_parent(path):
    while not path.exists():
        path = path.parent
    return path


class Host:
    def __init__(self, payload):
        self.p, o = payload, payload["opts"]
        self.entry, self.o = payload["set"], o
        self.name = self.entry["name"]
        self.job_name = f"ladder-{self.name}"
        self.work = expand(o["work"])
        self.repo = expand(o["repo"]) if o.get("repo") else None
        self.data = expand(o.get("data") or os.environ.get("RECCE_DATA_DIR") or "~/.cache/recce")
        self.imports = expand(o.get("imports") or "~/Recce/imports/testsets")
        self.url = o["studio_url"].rstrip("/") + "/api/v1"
        self.poll = o.get("poll", 30)
        self.state_file = self.work / "state" / f"{self.name}.json"
        self.state = read_json(self.state_file)
        self.problems = 0
        self._token = None
        self._tree = None
        self.steps = []
        self.catalog_file = self.work / "state" / "catalog.json"
        self.used_catalog = self.stopping = False
        self.measuring = ThreadPoolExecutor(max_workers=1)

    def save(self):
        self.state_file.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.state_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.state, indent=2))
        tmp.replace(self.state_file)

    def problem(self, *a):
        self.problems += 1
        say("PROBLEM:", *a)

    # the Studio

    def token(self):
        if self._token is None:
            self._token = os.environ.get("RECCE_STUDIO_TOKEN")
            if not self._token:
                home = expand(os.environ.get("RECCE_STUDIO_HOME") or "~/.local/share/recce/studio")
                path = expand(self.o["token_file"]) if self.o.get("token_file") else home / "token"
                try:
                    self._token = path.read_text().strip()
                except OSError as exc:
                    why = f"no Studio token: {path} cannot be read ({exc.strerror})"
                    raise lib.Refused(why) from exc
        return self._token

    def call(self, path, body=None, method=None):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(
            self.url + path, data=data, method=method or ("GET" if body is None else "POST"),
            headers={"Authorization": "Bearer " + self.token(), "Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=300) as r:
            return json.load(r)

    def ask(self, path, body=None, method=None):
        try:
            return self.call(path, body, method)
        except urllib.error.HTTPError as exc:
            said = exc.read()[:400].decode("utf-8", "replace")
            raise lib.Refused(f"{path}: HTTP {exc.code} {said}") from exc
        except (urllib.error.URLError, OSError, ValueError) as exc:
            raise lib.Refused(f"the Studio does not answer at {path}: {exc}") from exc

    def projects(self):
        found = self.ask("/projects")
        return found if isinstance(found, list) else found.get("projects", [])

    def catalog(self, name):
        view = self.ask("/catalogs")
        return view, next((c for c in view["catalogs"] if c["name"] == name), None)

    # where things are

    @property
    def catalog_name(self):
        return (self.entry.get("existing") or {}).get("catalog") or "Test sets"

    def project_dir(self):
        if self.o.get("project_dir"):
            return expand(self.o["project_dir"])
        wanted = (self.entry.get("existing") or {}).get("project") or self.entry["title"]
        _, cat = self.catalog(self.catalog_name)
        if cat is None:
            raise lib.Refused(f"the Studio has no catalog '{self.catalog_name}'")
        for folder in sorted(Path(cat["path"]).iterdir()):
            meta = read_json(folder / "recce" / "project.json")
            if meta and (meta.get("name") == wanted or folder.name == wanted
                         or meta.get("id") == self.state.get("project")):
                return folder
        raise lib.Refused(f"no project '{wanted}' in the catalog '{self.catalog_name}'")

    def photo_dir(self):
        return self.imports / self.name

    def source(self):
        return self.data / self.entry["source"]["path"]

    # step 1

    def need_bytes(self):
        """(bytes the unpacked set and the Studio's copy of it take, whether that is an estimate)."""
        if self.photo_dir().is_dir():
            return 0, False
        kind, src = self.entry["source"]["kind"], self.source()
        if kind == "dir":
            photos = [f for f in src.iterdir() if f.is_file() and lib.is_photo(f.name, self.entry)]
            size = sum(f.stat().st_size for f in photos)
            return 2 * size, False
        if kind == "zip":
            with zipfile.ZipFile(src) as z:
                items = z.infolist()
            photos = sum(i.file_size for i in items if lib.is_photo(i.filename, self.entry))
            return sum(i.file_size for i in items) + photos, False
        listed = subprocess.run(["bsdtar", "-tvf", str(src)], capture_output=True, text=True)
        size = lib.archive_listing_size(listed.stdout) if listed.returncode == 0 else None
        if size is None:
            return 6 * src.stat().st_size, True
        return 2 * size, False

    def missing_files(self, steps):
        missing = []
        if "project" in steps and not self.photo_dir().is_dir() and not self.source().exists():
            missing.append(self.source())
        ref = (self.entry.get("reference") or {}) if "measure" in steps else {}
        for u in ref.get("unpack", []):
            if not (self.refs_dir() / u["gives"]).exists() and not (self.data / u["archive"]).exists():
                missing.append(self.data / u["archive"])
        for spec in ref.get("files", {}).values():
            root, rel = spec.split(":", 1)
            if root == "data" and not (self.data / rel).exists():
                missing.append(self.data / rel)
        return missing

    def other_ladders(self):
        out = []
        for lock in sorted((self.work / "jobs" / "locks").glob("*.lock")):
            pid, _, holder = lock.read_text().strip().partition(" ")
            if pid.isdigit() and alive(int(pid)) and holder != self.job_name:
                out.append(f"ladder run '{holder}' is alive (pid {pid})")
        return out

    def check(self, mode, steps):
        """Changes nothing. Raises Refused with everything that stands in the way."""
        bad = []
        if shutil.which("git") is None:
            bad.append("git is not on the host")
        if "measure" in steps or "coach" in steps:
            if not self.repo or not (self.repo / ".git").exists():
                bad.append(f"no Recce checkout at {self.repo}: give --recce-repo")
            elif not self.python().exists():
                bad.append(f"no Python at {self.python()}: give --python")
        looked_for = steps if mode == "run" else [s for s in steps if s != "project"]
        for path in self.missing_files(looked_for):
            bad.append(f"missing on the host: {path}")
        if bad and self.entry.get("fetch"):
            bad.append("to fetch, on the host (data root " + str(self.data) + "):")
            bad += [f"  {line.replace('$DATA', str(self.data))}" for line in self.entry["fetch"]]
        health = self.ask("/health")
        say("check: the Studio answers, version", health.get("version"))
        passes = mode == "run" and bool({"project", "passes", "splat"} & set(steps))
        if passes:
            if not bad and "project" in steps:
                need, estimate = self.need_bytes()
                disk = shutil.disk_usage(existing_parent(self.photo_dir()))
                ok, said = lib.disk_ok(disk.free, need, self.o["min_free_gb"])
                say("check: disk", said + (" (an estimate from the archive's size)" if estimate else ""))
                if not ok:
                    bad.append("free disk would fall below the floor: " + said)
            view = self.ask("/nodes")
            if not lib.online_nodes(view):
                errors = [s.get("error") for s in view.get("servers", []) if s.get("error")]
                bad.append(f"no server with a node online answers {errors or ''}".strip())
            for product, nodes in lib.node_products(view).items():
                say(f"check: {product}:", ", ".join(nodes) if nodes else "no node online can make it")
            jobs = self.open_jobs()
            own = {x["job"] for x in (*self.state.get("passes", []), self.state.get("splat") or {})
                   if x.get("job") and not x.get("state")}
            resuming = any(j.get("job_id") in own and j.get("state") in ("queued", "running")
                           for _, j in jobs)
            busy = self.other_ladders()
            if not resuming:
                busy += lib.busy_reasons(view, self.ask("/activity"), jobs)
            if busy and not self.o.get("beside"):
                bad.append("something else is running (--beside to start all the same): " + "; ".join(busy))
            elif busy:
                say("check: running beside:", "; ".join(busy))
        elif self.entry.get("existing") or mode == "measure-only":
            say("check: project folder", self.project_dir())
        if bad:
            raise lib.Refused("\n".join(bad))
        say("check: ok")

    # step 2

    def unpack(self):
        out = self.photo_dir()
        if out.is_dir() and any(out.iterdir()):
            return out
        kind, src = self.entry["source"]["kind"], self.source()
        partial, tree = self.work / "unpack" / f"{self.name}.photos", self.work / "unpack" / f"{self.name}.tree"
        for d in (partial, tree):
            shutil.rmtree(d, ignore_errors=True)
            d.mkdir(parents=True)
        if kind == "zip":
            with zipfile.ZipFile(src) as z:
                z.extractall(tree)
        elif kind != "dir":
            subprocess.run(["bsdtar", "-xf", str(src), "-C", str(tree)], check=True)
        root = src if kind == "dir" else tree
        found = [f for f in sorted(root.rglob("*"))
                 if f.is_file() and not f.is_symlink() and lib.is_photo(f.name, self.entry)]
        if not found:
            raise lib.Refused(f"{src} holds no photograph matching {self.entry['photos']}")
        names = [f.name for f in found]
        if twice := sorted({n for n in names if names.count(n) > 1}):
            raise lib.Refused(f"{src} holds two photographs named {twice[0]}")
        for f in found:
            (shutil.copy2 if kind == "dir" else shutil.move)(str(f), str(partial / f.name))
        out.parent.mkdir(parents=True, exist_ok=True)
        if out.is_dir():
            out.rmdir()
        shutil.move(str(partial), str(out))
        shutil.rmtree(tree)
        return out

    def open_catalog(self):
        view, cat = self.catalog(self.catalog_name)
        if cat is None:
            view = self.ask("/catalogs", {"name": self.catalog_name})
            cat = next(c for c in view["catalogs"] if c["name"] == self.catalog_name)
            say("project: catalog made:", self.catalog_name)
        self.used_catalog = True
        if view.get("open") != cat["id"]:
            was = self.name_of(view, view.get("open"))
            if view.get("open"):
                record = {"id": view["open"], "name": was, "ours": cat["id"]}
                self.catalog_file.parent.mkdir(parents=True, exist_ok=True)
                self.catalog_file.write_text(json.dumps(record))
            self.ask(f"/catalogs/{cat['id']}/open", method="POST")
            say(f"project: the Studio's open catalog is now '{self.catalog_name}'; it was '{was}'")

    @staticmethod
    def name_of(view, catalog_id):
        return next((c["name"] for c in view["catalogs"] if c["id"] == catalog_id), catalog_id)

    def open_jobs(self):
        return [(p.get("name"), j) for p in self.projects() for j in self.ask(f"/projects/{p['id']}/jobs")]

    def restore_catalog(self):
        """Opens the catalog that was open before, unless something is running by then."""
        before = read_json(self.catalog_file)
        if not before or not self.used_catalog:
            return
        was = before["name"]
        try:
            for attempt in range(1 if self.stopping else 3):
                if attempt:
                    time.sleep(self.poll)
                view = self.ask("/catalogs")
                if view.get("open") != before["ours"]:
                    now = self.name_of(view, view.get("open"))
                    say(f"catalog: '{now}' is open now, not the one this run opened; left as it is")
                    self.catalog_file.unlink()
                    return
                busy = self.other_ladders() + lib.busy_reasons(
                    self.ask("/nodes"), self.ask("/activity"), self.open_jobs())
                if not busy:
                    self.ask(f"/catalogs/{before['id']}/open", method="POST")
                    say(f"catalog: switched back to '{was}'")
                    self.catalog_file.unlink()
                    return
            say(f"WARNING: catalog NOT switched back to '{was}', something is running: {'; '.join(busy)}."
                " Open it in the Studio when that ends; a later run of this skill also tries.")
        except lib.Refused as exc:
            self.problem(f"catalog: not switched back to '{was}': {exc}")

    def project(self):
        self.open_catalog()
        title = self.entry["title"]
        prj = next((p["id"] for p in self.projects() if p["name"] == title), None)
        if prj is None:
            prj = self.ask("/projects", {"name": title, "workflow": {"id": self.entry["workflow"]}})["id"]
            say("project: made", prj, f"'{title}'")
        else:
            say("project: reusing", prj, f"'{title}'")
        if self.state.get("project") not in (None, prj):
            say("project: not the project of the earlier run; its passes are forgotten")
            self.state = {}
        self.state["project"] = prj
        self.save()
        have = self.ask(f"/projects/{prj}").get("photo_count", 0)
        if not have:
            folder = self.unpack()
            files = sum(1 for _ in folder.iterdir())
            places = Path.home() / "Recce" / "imports"
            body = ({"root": "imports", "rel": folder.relative_to(places).as_posix()}
                    if folder.is_relative_to(places) else {"folder": str(folder)})
            say("project: importing", files, "files from", folder)
            got = self.ask(f"/projects/{prj}/import", body)
            say("project: import answered", json.dumps(got)[:300])
            last, same, t0 = -1, 0, time.time()
            while have < files and same < 4 and time.time() - t0 < 3600:
                time.sleep(self.poll / 2)
                have = self.ask(f"/projects/{prj}").get("photo_count", 0)
                same = same + 1 if have == last and have > 0 else 0
                last = have
        say("project:", have, "photographs")
        if not have:
            raise lib.Refused("the project has no photographs after the import")
        expected = self.entry.get("expected_photos")
        if isinstance(expected, int) and have != expected:
            say(f"WARNING: the list expects {expected} photographs, the project has {have}")

    # steps 3 and 6

    def watch_job(self, prj, job, label, limit):
        last, t0, heard = None, time.time(), time.time()
        while True:
            time.sleep(self.poll)
            try:
                found = self.call(f"/projects/{prj}/jobs/{job}")
                heard = time.time()
            except (urllib.error.URLError, OSError, ValueError) as exc:
                say(label, "asking again:", repr(exc)[:160])
                if time.time() - heard > SILENT_LIMIT_S:
                    return None
                continue
            _, ended, line = lib.job_line(found)
            if line != last:
                say(label, line)
                last = line
            if ended:
                if found.get("warnings"):
                    say(label, "warnings:", json.dumps(found["warnings"])[:400])
                if found.get("error"):
                    say(label, "error:", str(found["error"])[:400])
                say(label, "ENDED", found.get("state"), f"after {(time.time() - t0) / 60:.1f} min of watching")
                return found
            if time.time() - t0 > limit:
                return None

    def run_job(self, record, body, label, limit):
        self.start_job(record, body, label)
        self.follow_job(record, label, limit)

    def start_job(self, record, body, label):
        """Starts the job of `record`, unless it was started before."""
        prj = self.state["project"]
        if not record.get("job"):
            record["job"] = self.ask(f"/projects/{prj}/full-pass", body)["job_id"]
            self.save()
            say(label, "started", record["job"])
        else:
            say(label, "following", record["job"], "started earlier")

    def follow_job(self, record, label, limit):
        found = self.watch_job(self.state["project"], record["job"], label, limit)
        if found is None:
            self.problem(label, "gave up watching job", record["job"],
                         "(it may still run; run again to follow it)")
            raise lib.Refused("a job is left unfinished")
        record["state"] = found.get("state")
        record["rec"] = (found.get("result") or {}).get("reconstruction")
        self.save()
        if record["state"] != "done":
            self.problem(label, record["state"])

    def passes(self):
        if not self.state.get("project"):
            raise lib.Refused("no project recorded for this set: run the project step first")
        self.open_catalog()
        records = [r for r in self.state.get("passes", []) if r.get("state") in (None, "done")]
        self.state["passes"] = records
        while len(records) < self.o["runs"]:
            records.append({})
        if any(r.get("state") != "done" for r in records):
            self.state.pop("measured", None)
            self.state.pop("coached", None)
        early = self.prepare_singles() if "measure" in self.steps else None
        finished, waiting = [], []
        try:
            for n, record in enumerate(records, 1):
                label = f"passes: {n} of {len(records)}"
                if record.get("state") != "done":
                    try:
                        self.start_job(record, {"from_scratch": True}, label)
                        # The next pass is under way: the finished ones are measured beside it.
                        self.measure_singles(early, waiting, finished)
                        self.follow_job(record, label, PASS_LIMIT_S)
                    except lib.Refused:
                        self.state["passes"] = [r for r in records if r.get("job")]
                        self.save()
                        raise
                else:
                    say(label, f"already done ({record['rec']})")
                if record.get("state") == "done" and record.get("rec"):
                    finished.append(record["rec"])
                    waiting.append(record["rec"])
        finally:
            self.measure_singles(early, waiting, finished)
        done = sum(r.get("state") == "done" for r in records)
        say(f"passes: {done} of {len(records)} finished")
        if not done:
            raise lib.Refused("no pass finished")

    def prepare_singles(self):
        """What measuring a pass on its own needs; None, with a problem said, when it cannot."""
        try:
            tree, project = self.worktree(), self.project_dir()
            refs, kind = self.reference()
        except (lib.Refused, OSError, subprocess.SubprocessError) as exc:
            self.problem("the passes are not measured as they finish:", exc)
            return None
        return tree, project, refs, kind, self.results_dir()

    def measure_singles(self, early, waiting, finished):
        """Queues `waiting` for the one measuring thread and empties it."""
        while early and waiting and not self.stopping:
            self.measuring.submit(self.single, early, waiting.pop(0), finished[0])

    def single(self, early, rec_id, first_id):
        tree, project, refs, kind, out = early
        try:
            folder = project / "recce" / "reconstructions"
            rec, one = folder / rec_id, out / "single" / rec_id
            card = one / "scorecard.json"
            if not card.exists():
                args = lib.ruler_command(self.python(), rec, project / "runs", one, [rec], refs, kind,
                                         self.usage_file(out), frame=folder / first_id)
                rc, took, _ = self.recon(tree, args, one / "ruler.log")
                say("single:", rec_id, f"exit {rc}, {took:.0f} s")
                if rc:
                    return
            (one / "summary.json").write_text(json.dumps(read_json(card).get("summary"), indent=2))
        except Exception as exc:  # a thread's error is otherwise lost
            self.problem("single:", rec_id, repr(exc))

    def splat(self):
        if not self.state.get("project"):
            raise lib.Refused("no project recorded for this set")
        record = self.state.get("splat") or {}
        if record.get("state") == "done":
            say("splat: already done")
            return
        if record.get("state"):
            record = {}
        if not record.get("job") and not lib.node_products(self.ask("/nodes"))["splat"]:
            self.problem("splat: no node online can train one (is the machine that trains splats awake?)")
            return
        self.open_catalog()
        self.state["splat"] = record
        self.run_job(record, {"add": ["splat"]}, "splat:", SPLAT_LIMIT_S)

    # steps 4 and 5

    def python(self):
        return expand(self.o["python"]) if self.o.get("python") else self.repo / ".venv" / "bin" / "python"

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.repo), *args], capture_output=True, text=True)

    def worktree(self):
        if self._tree:
            self.state["sha"] = self._tree.name
            self.save()
            return self._tree
        at = self.o.get("at") or "origin/main"
        found = self.git("rev-parse", "--verify", "--quiet", at + "^{commit}")
        if found.returncode:
            self.git("fetch", "-q", "origin")
            found = self.git("rev-parse", "--verify", "--quiet", at + "^{commit}")
        if found.returncode:
            raise lib.Refused(f"the Recce checkout on the host has no commit {at}")
        sha = found.stdout.strip()
        tree = self.work / "wt" / sha[:12]
        if not (tree / "src").is_dir():
            tree.parent.mkdir(parents=True, exist_ok=True)
            made = self.git("worktree", "add", "--detach", "--force", str(tree), sha)
            if made.returncode:
                raise lib.Refused(f"git worktree add failed: {made.stderr.strip()}")
        say("measure: Recce code at", self.git("log", "-1", "--format=%h %ci %s", sha).stdout.strip())
        self.state["sha"] = sha[:12]
        self.save()
        self._tree = tree
        return tree

    def recon(self, tree, args, log):
        tmp = self.work / "tmp"
        tmp.mkdir(parents=True, exist_ok=True)
        env = os.environ | {"PYTHONPATH": str(tree / "src"), "TMPDIR": str(tmp),
                            "PYTHONDONTWRITEBYTECODE": "1"}
        t0 = time.time()
        p = subprocess.run(args, cwd=tree, env=env, capture_output=True, text=True)
        log.parent.mkdir(parents=True, exist_ok=True)
        log.write_text(p.stdout + "\n--- stderr\n" + p.stderr)
        if p.returncode:
            self.problem(f"exit {p.returncode}, {log}:", p.stderr.strip()[-400:])
        return p.returncode, time.time() - t0, p.stdout

    def reconstructions(self, project):
        folder = project / "recce" / "reconstructions"
        if named := self.o.get("recs"):
            found = [folder / r for r in named]
            if missing := [str(f) for f in found if not (f / "datasheet.json").exists()]:
                raise lib.Refused(f"no reconstruction at {missing[0]}")
            return found
        ours = [folder / r["rec"] for r in self.state.get("passes", [])
                if r.get("state") == "done" and r.get("rec")]
        if ours and all((f / "datasheet.json").exists() for f in ours):
            return ours
        every = [(f, read_json(f / "datasheet.json")) for f in sorted(folder.glob("rec-*"))]
        picked, scratch = lib.pick_reconstructions(every, self.o["runs"])
        if not picked:
            raise lib.Refused(f"no finished full pass under {folder}")
        if not scratch:
            say("WARNING: none of these passes is recorded as from scratch;"
                " they may not be independent runs")
        return picked

    def reference(self):
        ref = self.entry.get("reference")
        if not ref:
            return None, None
        for u in ref.get("unpack", []):
            if (self.refs_dir() / u["gives"]).exists():
                continue
            self.refs_dir().mkdir(parents=True, exist_ok=True)
            archive = str(self.data / u["archive"])
            member = [u["member"]] if u.get("member") else []
            subprocess.run(["bsdtar", "-xf", archive, "-C", str(self.refs_dir()), *member], check=True)
        files = {}
        for name, spec in ref["files"].items():
            root, rel = spec.split(":", 1)
            base = self.data if root == "data" else self.refs_dir()
            found = sorted(base.glob(rel))
            if found:
                files[name] = found[0]
            else:
                self.problem(f"measure: reference {name} is not there: {base / rel}")
        return files, ref["kind"]

    def refs_dir(self):
        return self.work / "refs" / self.name

    def usage_file(self, out):
        server = expand(self.o.get("server_dir") or os.environ.get("RECCE_SERVER_DIR")
                        or "~/.local/share/recce/server-data")
        try:
            db = sqlite3.connect((server / "server.sqlite").as_uri() + "?mode=ro", uri=True)
            db.row_factory = sqlite3.Row
            rows = [{k: r[k] for k in r.keys() if k != "member_id"}
                    for r in db.execute("select * from usage order by started_at")]
            db.close()
        except sqlite3.Error as exc:
            say(f"measure: no usage rows ({server}/server.sqlite: {exc}); cost is not measured")
            return None
        out.mkdir(parents=True, exist_ok=True)
        (out / "usage.json").write_text(json.dumps(rows))
        return out / "usage.json"

    def results_dir(self):
        return self.work / "results" / self.name / self.state["sha"]

    def measure(self):
        tree = self.worktree()
        project = self.project_dir()
        recs = self.reconstructions(project)
        refs, kind = self.reference()
        out = self.results_dir()
        usage = self.usage_file(out)
        cards = []
        for rec in recs:
            one = out / rec.name
            card = one / "scorecard.json"
            others = [r.name for r in recs if r != rec]
            if card.exists() and read_json(card).get("options", {}).get("repeat") == others:
                say("measure:", rec.name, "already measured")
            else:
                card.unlink(missing_ok=True)
                args = lib.ruler_command(self.python(), rec, project / "runs", one, recs, refs, kind, usage)
                rc, took, _ = self.recon(tree, args, one / "ruler.log")
                say("measure:", rec.name, f"exit {rc}, {took:.0f} s")
                if rc:
                    continue
            (one / "summary.json").write_text(json.dumps(read_json(card).get("summary"), indent=2))
            cards.append(card)
        self.state["measured"] = [r.name for r in recs]
        self.save()
        if not cards:
            raise lib.Refused("no reconstruction could be measured")
        if len(cards) >= 2:
            rc, _, table = self.recon(tree, lib.compare_command(self.python(), cards, out / "ranges.json"),
                                      out / "compare.log")
            if not rc:
                (out / "ranges.txt").write_text(table)
                say("measure: ranges written")
        else:
            (out / "ranges.txt").unlink(missing_ok=True)
            say("measure: one scorecard, so no ranges")

    def coach(self):
        tree = self.worktree()
        project = self.project_dir()
        rec = self.reconstructions(project)[0]
        out = self.results_dir()
        card = out / rec.name / "scorecard.json"
        args = lib.coach_command(self.python(), rec, project / "runs", out / "coach.json",
                                 card if card.exists() else None)
        rc, took, text = self.recon(tree, args, out / "coach.log")
        if not rc:
            (out / "coach.txt").write_text(text)
            self.state["coached"] = True
            self.save()
        say("coach:", rec.name, f"exit {rc}, {took:.0f} s")

    # the job

    def job(self, mode, steps):
        if self.o.get("fresh"):
            self.state = {k: v for k, v in self.state.items() if k == "project"}
            self.save()
        say("start:", self.name, mode, "steps:", " ".join(steps))
        self.steps = steps
        code = 0
        try:
            for step in steps:
                if step == "fetch":
                    continue
                if step == "measure":
                    self.drain()
                say(f"step {step}")
                if step == "check":
                    self.check(mode, steps)
                else:
                    getattr(self, step)()
        except lib.Refused as exc:
            say("STOPPED:", exc)
            code = 2
        finally:
            self.drain()
            self.restore_catalog()
        say(f"finished with {self.problems} problem(s)" if self.problems else "finished")
        return code or (1 if self.problems else 0)

    def stop(self, *_):
        self.stopping = True
        sys.exit(143)

    def drain(self):
        """Waits for the passes being measured; a new queue takes what comes after."""
        self.measuring.shutdown(wait=True, cancel_futures=self.stopping)
        self.measuring = ThreadPoolExecutor(max_workers=1)


def start(host, payload, sources):
    mode, steps = payload["mode"], payload["steps"]
    pid_file = host.work / "jobs" / f"{host.job_name}.pid"
    if pid_file.exists() and alive(int(pid_file.read_text().strip() or 0)):
        say(f"'{host.job_name}' is already running: following it;"
            " this command's options are not applied")
        return 0
    if "check" in steps:
        host.check(mode, steps)
    bundle = host.work / "bundle" / f"{host.name}-{time.strftime('%Y%m%d-%H%M%S')}-{os.getpid()}"
    bundle.mkdir(parents=True)
    for name, text in sources.items():
        (bundle / name).write_text(text)
    (bundle / "payload.json").write_text(json.dumps(payload))
    lock = host.job_name if host.o.get("beside") else LOCK
    env = os.environ | {"LONG_JOB_DIR": str(host.work / "jobs")}
    command = [sys.executable or "python3", "-u", "-B",
               str(bundle / "ladder_host.py"), str(bundle / "payload.json")]
    started = subprocess.run(
        ["bash", str(bundle / "long-job.sh"), "start", host.job_name, "--lock", lock,
         "--cwd", str(bundle), "--", *command],
        env=env, capture_output=True, text=True)
    if started.returncode:
        raise lib.Refused(started.stderr.strip())
    say(started.stdout.splitlines()[0])
    say("log on the host:", host.work / "jobs" / f"{host.job_name}.log")
    return 0


def log(host, payload):
    """The job's log from line `log_from`, then one line saying where it stands."""
    if payload["opts"].get("status"):
        try:
            view = host.ask("/catalogs")
            before = read_json(host.catalog_file)
            later = f"; to be switched back to '{before['name']}'" if before else ""
            print(f"studio: the open catalog is '{host.name_of(view, view.get('open'))}'{later}")
        except lib.Refused as exc:
            print("studio: which catalog is open is unknown:", exc)
    path = host.work / "jobs" / f"{host.job_name}.log"
    if not path.exists():
        print("@@STATE unknown 0")
        return 0
    lines = path.read_text(errors="replace").split("\n")[:-1]
    for line in lines[payload["opts"].get("log_from", 0):]:
        print(line)
    ended = [x for x in lines if x.startswith("EXIT=")]
    pid = (host.work / "jobs" / f"{host.job_name}.pid").read_text().strip()
    state = ended[-1] if ended else "running" if alive(int(pid)) else "dead"
    print(f"@@STATE {state} {len(lines)}")
    return 0


def fetch(host):
    if not host.state.get("sha"):
        raise lib.Refused("nothing has been measured for this set")
    root = host.results_dir()
    recs = set(host.state.get("measured", []))
    recs |= {r.get("rec") for r in host.state.get("passes", [])}
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
        for f in sorted(root.rglob("*")):
            rel = f.relative_to(root)
            if not f.is_file() or not lib.fetch_wanted(f.name):
                continue
            if len(rel.parts) == 1:
                current = host.state.get("coached" if f.name == "coach.txt" else "measured")
            else:
                rec = rel.parts[1] if rel.parts[0] == "single" else rel.parts[0]
                # summary.json is written after the ruler ends: without it the pictures may be half made.
                current = rec in recs and (f.parent / "summary.json").exists()
            if current:
                tar.add(f, arcname=f"{host.name}/{host.state['sha']}/{rel.as_posix()}")
    print(FETCH_BEGIN)
    print(base64.encodebytes(buffer.getvalue()).decode(), end="")
    print(FETCH_END)
    return 0


def remote(payload, sources=None):
    try:
        host = Host(payload)
        action = payload["action"]
        if action == "check":
            host.check(payload["mode"], payload["steps"])
            return 0
        if action == "start":
            return start(host, payload, sources)
        if action == "log":
            return log(host, payload)
        if action == "fetch":
            return fetch(host)
        signal.signal(signal.SIGTERM, host.stop)
        return host.job(payload["mode"], payload["steps"])
    except lib.Refused as exc:
        print("REFUSED:", exc, flush=True)
        return 2


if __name__ == "__main__":
    sys.exit(remote(json.loads(Path(sys.argv[1]).read_text()) | {"action": "job"}))
