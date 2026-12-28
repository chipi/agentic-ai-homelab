#!/usr/bin/env python3
"""Tests of ladder-run without network or a host: the pure parts, and the whole script against a
stand-in Studio, a stand-in Recce checkout and a stand-in for host-run that runs here.
Temporary folders go under $LADDER_TEST_DIR, else $TMPDIR."""

import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True

import ladder  # noqa: E402
import ladder_lib as lib  # noqa: E402

LISTING = json.loads((HERE.parent / "sets.json").read_text())
BASE = os.environ.get("LADDER_TEST_DIR") or os.environ.get("TMPDIR")


def idle_view(**node):
    n = {"name": "n1", "state": "idle", "stages": ["sfm/colmap", "splat/brush"], "task": None} | node
    return {"servers": [{"label": "srv", "reachable": True, "nodes": [n], "queue": []}]}


class TheList(unittest.TestCase):
    def test_every_entry_can_be_planned_or_says_why_not(self):
        names = [e["name"] for e in LISTING["sets"]]
        self.assertEqual(len(names), len(set(names)))
        for e in LISTING["sets"]:
            if not e.get("unestablished") and not e.get("existing"):
                for key in ("title", "workflow", "source", "photos", "licence", "url", "fetch"):
                    self.assertIn(key, e, e["name"])

    def test_unknown_and_unestablished_and_existing(self):
        with self.assertRaisesRegex(lib.Refused, "not in the list"):
            lib.get_set(LISTING, "nope")
        with self.assertRaises(lib.Refused):
            lib.refuse_mode(lib.get_set(LISTING, "sweet-corals-sample"), "run")

    def test_own_projects_come_from_a_local_file_and_are_measure_only(self):
        self.assertEqual([e for e in LISTING["sets"] if e.get("existing")], [])
        own = {"sets": [{"name": "porch", "existing": {"catalog": "Default", "project": "Front-porch"}}]}
        entry = lib.get_set(lib.with_local(LISTING, own), "porch")
        self.assertEqual(entry["title"], "Front-porch")
        with self.assertRaisesRegex(lib.Refused, "measure-only"):
            lib.refuse_mode(entry, "run")
        lib.refuse_mode(entry, "measure-only")
        for bad in ({"name": "odm-aukerman", "existing": {"project": "p"}}, {"name": "x y"}, {"name": "attic"}):
            with self.assertRaises(lib.Refused):
                lib.with_local(LISTING, {"sets": [bad]})

    def test_the_preview_picture_is_left_out(self):
        e = lib.get_set(LISTING, "odm-aukerman")
        self.assertFalse(lib.is_photo("x-master/aukerman.png", e))
        self.assertTrue(lib.is_photo("x-master/images/DSC00229.JPG", e))
        self.assertFalse(lib.is_photo("images/._DSC00229.JPG", e))


class Decisions(unittest.TestCase):
    def test_steps(self):
        self.assertEqual(lib.plan_steps("run"), list(lib.STEPS))
        self.assertEqual(lib.plan_steps("measure-only"), ["check", "measure", "coach", "fetch"])
        self.assertEqual(lib.plan_steps("run", skip=["splat"], only=["splat", "coach"]), ["coach"])
        with self.assertRaises(lib.Refused):
            lib.plan_steps("run", skip=["slpat"])

    def test_disk_floor(self):
        self.assertTrue(lib.disk_ok(300e9, 100e9, 200)[0])
        self.assertFalse(lib.disk_ok(300e9, 101e9, 200)[0])

    def test_archive_listing(self):
        line = "-rw-r--r--  0 a b  100 Jan  1 2026 p/one two.jpg\n"
        self.assertEqual(lib.archive_listing_size(line * 2), 200)
        self.assertIsNone(lib.archive_listing_size("garbage\n"))

    def test_job_states(self):
        state, ended, line = lib.job_line(
            {"state": "running", "stages": [{"stage": "sfm", "state": "done", "node": "n1"}]})
        self.assertEqual((state, ended, line), ("running", False, "running sfm=done@n1"))
        for state in ("done", "failed", "cancelled"):
            self.assertTrue(lib.job_line({"state": state})[1])

    def test_refuses_when_something_runs(self):
        self.assertEqual(lib.busy_reasons(idle_view(), {"items": []}, [("p", {"state": "done"})]), [])
        self.assertTrue(lib.busy_reasons(idle_view(task={"id": 1}), {"items": []}))
        self.assertTrue(lib.busy_reasons(idle_view(), {"items": [{"kind": "capture_open"}]}))
        self.assertTrue(lib.busy_reasons(idle_view(), {"items": []}, [("p", {"state": "running"})]))

    def test_products_count_only_nodes_online(self):
        self.assertEqual(lib.node_products(idle_view())["splat"], ["n1"])
        self.assertEqual(lib.node_products(idle_view(state="offline"))["splat"], [])

    def test_chooses_from_scratch_passes_over_a_later_added_one(self):
        def sheet(at, scratch):
            return {"kind": "full", "made_at": at, "provenance": {"made_by": {"from_scratch": scratch}}}

        found = [("a", sheet("1", True)), ("b", sheet("2", True)), ("c", sheet("3", False))]
        self.assertEqual(lib.pick_reconstructions(found, 3), (["a", "b"], True))
        self.assertEqual(lib.pick_reconstructions([found[2]], 3), (["c"], False))

    def test_ruler_command_from_a_sets_references(self):
        refs = {"cameras": Path("/r/cams"), "surface": Path("/r/s.mlp")}
        args = lib.ruler_command("py", "/a", "/runs", "/out", ["/a", "/b", "/c"], refs, "a scan")
        text = " ".join(args)
        self.assertIn("--frame-of /a --repeat /b --repeat /c", text)
        self.assertIn("--reference-cameras /r/cams --reference-surface /r/s.mlp --reference-kind a scan", text)
        self.assertNotIn("--control-points", text)
        self.assertNotIn("--reference-kind", lib.ruler_command("py", "/a", "/runs", "/out", ["/a"]))


class Dry(unittest.TestCase):
    def test_dry_run_contacts_nothing(self):
        out = io.StringIO()
        with mock.patch.object(ladder.subprocess, "run", side_effect=AssertionError("contacted")), \
                contextlib.redirect_stdout(out):
            code = ladder.main(["run", "odm-aukerman", "--dry-run"])
        self.assertEqual(code, 0)
        self.assertIn("passes: run 3 full passes", out.getvalue())
        self.assertTrue(out.getvalue().rstrip().endswith("EXIT=0"))


class Studio(BaseHTTPRequestHandler):
    """Just enough of the Studio's API; a pass writes a reconstruction folder."""

    world = None

    def log_message(self, *a):
        pass

    def answer(self, body):
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        w, path = self.world, self.path.removeprefix("/api/v1")
        parts = path.strip("/").split("/")
        if path == "/health":
            return self.answer({"version": "test"})
        if path == "/nodes":
            return self.answer(w["nodes"])
        if path == "/activity":
            return self.answer({"items": []})
        if path == "/catalogs":
            return self.answer({"open": w["open"], "catalogs": w["catalogs"]})
        if path == "/projects":
            return self.answer(list(w["projects"].values()))
        if len(parts) == 2:
            return self.answer(w["projects"][parts[1]])
        if len(parts) == 3:
            return self.answer([])
        return self.answer(w["jobs"][parts[3]])

    def do_POST(self):
        w, path = self.world, self.path.removeprefix("/api/v1")
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length)) if length else {}
        parts = path.strip("/").split("/")
        w["posts"].append((path, body))
        if path == "/catalogs":
            folder = w["root"] / "catalog"
            folder.mkdir()
            w["catalogs"].append({"id": "c1", "name": body["name"], "path": str(folder)})
            return self.answer({"open": w["open"], "catalogs": w["catalogs"]})
        if parts[0] == "catalogs":
            w["open"] = parts[1]
            return self.answer({"open": w["open"], "catalogs": w["catalogs"]})
        if path == "/projects":
            folder = w["root"] / "catalog" / body["name"].replace(" ", "-")
            (folder / "recce").mkdir(parents=True)
            (folder / "recce" / "project.json").write_text(json.dumps({"id": "p1", "name": body["name"]}))
            w["projects"]["p1"] = {"id": "p1", "name": body["name"], "photo_count": 0}
            w["folder"] = folder
            return self.answer({"id": "p1"})
        if parts[-1] == "import":
            w["projects"]["p1"]["photo_count"] = 2
            return self.answer({"found": 2})
        if w["fail_pass"]:
            return self.send_error(409)
        if w["busy_after_pass"]:
            w["nodes"] = w["busy_after_pass"]
        job = f"j{len(w['jobs']) + 1}"
        rec = f"rec-{job}"
        folder = w["folder"] / "recce" / "reconstructions" / rec
        folder.mkdir(parents=True)
        (folder / "datasheet.json").write_text(json.dumps({
            "kind": "full", "made_at": job,
            "provenance": {"made_by": {"from_scratch": body.get("from_scratch", False)}}}))
        w["jobs"][job] = {"job_id": job, "state": "done", "stages": [], "result": {"reconstruction": rec}}
        return self.answer({"job_id": job})


RULER = """import json, sys, time
from pathlib import Path
a = sys.argv[1:]
out = Path(a[a.index("--out") + 1])
if a[0] == "compare":
    out.write_text("{}"); print("the ranges table")
else:
    if "single" in out.parts:
        time.sleep(0.6)
    out.mkdir(parents=True, exist_ok=True)
    repeat = [Path(a[i + 1]).name for i, x in enumerate(a) if x == "--repeat"]
    (out / "scorecard.json").write_text(json.dumps({"summary": {"placed": 2}, "options": {"repeat": repeat}}))
    (out / "panel.png").write_bytes(b"png")
"""


class WholeScript(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(dir=BASE, prefix="ladder-test-"))
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        home = self.root / "home"
        (home / ".local/share/recce/studio").mkdir(parents=True)
        (home / ".local/share/recce/studio/token").write_text("t")
        data = self.root / "data/datasets/showcase/odm-aukerman"
        data.mkdir(parents=True)
        with zipfile.ZipFile(data / "master.zip", "w") as z:
            for name in ("m/images/a.JPG", "m/images/b.JPG", "m/aukerman.png", "m/README.md"):
                z.writestr(name, "x")
        repo = self.root / "repo"
        for tool, text in (("ruler", RULER), ("coach", "from pathlib import Path\nprint('advice')\n")):
            (repo / "src/recon" / tool).mkdir(parents=True)
            (repo / "src/recon" / tool / "__main__.py").write_text(text)
            (repo / "src/recon" / tool / "__init__.py").write_text("")
        (repo / "src/recon/__init__.py").write_text("")
        git = ["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid",
               "-c", "commit.gpgsign=false", "-c", "core.hooksPath=" + os.devnull]
        for args in (["init", "-q"], ["add", "."], ["commit", "-q", "-m", "x"]):
            subprocess.run(git + args, check=True)
        runner = self.root / "host-run.sh"
        runner.write_text(f'exec "{sys.executable}" "$2"\n')
        Studio.world = self.world = {
            "root": self.root, "open": "c0", "projects": {}, "jobs": {}, "posts": [],
            "catalogs": [{"id": "c0", "name": "Home", "path": str(self.root / "home-catalog")}],
            "nodes": idle_view(), "busy_after_pass": None,
            "fail_pass": False}
        server = ThreadingHTTPServer(("127.0.0.1", 0), Studio)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        env = {"HOME": str(home), "LADDER_HOST_RUN": str(runner), "PYTHONDONTWRITEBYTECODE": "1",
               "no_proxy": "*"}
        patch = mock.patch.dict(os.environ, env)
        patch.start()
        self.addCleanup(patch.stop)
        for name in ("RECCE_STUDIO_TOKEN", "RECCE_STUDIO_HOME", "RECCE_SERVER_DIR", "RECCE_DATA_DIR",
                     "LADDER_LOCAL_DIR"):
            os.environ.pop(name, None)
        self.args = [
            "--host", "stand-in", "--work", str(self.root / "work"), "--recce-repo", str(repo),
            "--data-dir", str(self.root / "data"), "--python", sys.executable, "--at", "HEAD",
            "--studio-url", f"http://127.0.0.1:{server.server_port}", "--out", str(self.root / "out"),
            "--poll", "0.1", "--min-free-gb", "0"]

    def ladder(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = ladder.main([*args, *self.args])
        return code, out.getvalue()

    def test_run_then_measure_only(self):
        code, text = self.ladder("check", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertFalse((self.root / "work").exists(), "check wrote on the host")
        self.assertEqual(self.world["posts"], [])

        code, text = self.ladder("run", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertTrue(text.rstrip().endswith("EXIT=0"))
        bodies = [b for p, b in self.world["posts"] if p.endswith("full-pass")]
        self.assertEqual(bodies, [{"from_scratch": True}] * 3 + [{"add": ["splat"]}])
        imported = self.root / "home/Recce/imports/testsets/odm-aukerman"
        self.assertEqual(sorted(p.name for p in imported.iterdir()), ["a.JPG", "b.JPG"])
        got = {p.name for p in (self.root / "out/odm-aukerman").rglob("*") if p.is_file()}
        self.assertEqual(got, {"panel.png", "summary.json", "ranges.json", "ranges.txt", "coach.txt"})
        singles = sorted(p.parent.name for p in (self.root / "out").rglob("single/*/panel.png"))
        self.assertEqual(singles, ["rec-j1", "rec-j2", "rec-j3"])
        self.assertLess(text.index("passes: 2 of 3 started"), text.index("single: rec-j1 exit"))
        self.assertLess(text.index("passes: 3 of 3 started"), text.index("single: rec-j1 exit"))
        self.assertLess(text.index("single: rec-j3 exit"), text.index("step measure"))
        self.assertEqual(text.count("transport: host-run"), 1)
        self.assertEqual(self.world["open"], "c0", text)
        self.assertIn("switched back to 'Home'", text)

        posts = len(self.world["posts"])
        code, text = self.ladder("run", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertIn("already done", text)
        self.assertEqual([p for p, _ in self.world["posts"][posts:] if p.endswith("full-pass")], [])

        posts = len(self.world["posts"])
        code, text = self.ladder("measure-only", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertEqual(len(self.world["posts"]), posts, "measure-only changed the Studio")

    def test_catalog_is_restored_when_the_run_fails(self):
        self.world["fail_pass"] = True
        code, text = self.ladder("run", "odm-aukerman")
        self.assertEqual(code, 2, text)
        self.assertEqual(self.world["open"], "c0", text)

    def test_catalog_is_left_when_something_started_meanwhile(self):
        self.world["busy_after_pass"] = idle_view(task={"id": 9})
        code, text = self.ladder("run", "odm-aukerman", "--skip", "splat")
        self.assertIn("catalog NOT switched back to 'Home'", text)
        self.assertEqual(self.world["open"], "c1", text)
        code, text = self.ladder("status", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertIn("the open catalog is 'Test sets'; to be switched back to 'Home'", text)

    def test_fetch_before_the_comparison_brings_the_singles(self):
        code, text = self.ladder("run", "odm-aukerman", "--only", "check", "--only", "project", "--only",
                                 "passes", "--only", "measure", "--runs", "1", "--no-wait")
        self.assertEqual(code, 0, text)
        code, text = self.ladder("watch", "odm-aukerman")
        self.assertEqual(code, 0, text)
        state = self.root / "work/state/odm-aukerman.json"
        kept = json.loads(state.read_text())
        del kept["measured"]
        state.write_text(json.dumps(kept))
        code, text = self.ladder("fetch", "odm-aukerman")
        self.assertEqual(code, 0, text)
        got = sorted(str(p.relative_to(self.root / "out")) for p in (self.root / "out").rglob("panel.png"))
        self.assertTrue(any("/single/rec-j1/" in g for g in got), got)
        self.assertEqual(list((self.root / "out").rglob("ranges.txt")), [])

    def test_a_host_unknown_to_host_run_goes_over_plain_ssh(self):
        refusal = subprocess.run(["bash", str(ladder.HOST_RUN), "no-such-host", __file__],
                                 capture_output=True, text=True, check=False)
        self.assertEqual(refusal.returncode, 2)
        self.assertIn("host-run: unknown host", refusal.stderr)
        fake = self.root / "bin"
        fake.mkdir()
        (fake / "ssh").write_text(f'#!/bin/sh\nexec "{sys.executable}" -\n')
        (fake / "ssh").chmod(0o755)
        with mock.patch.dict(os.environ, {"LADDER_HOST_RUN": str(ladder.HOST_RUN),
                                          "PATH": f"{fake}{os.pathsep}{os.environ['PATH']}"}):
            code, text = self.ladder("check", "odm-aukerman")
        self.assertEqual(code, 0, text)
        self.assertIn("transport: plain ssh (host-run does not know 'stand-in')", text)

    def test_refuses_beside_a_running_task(self):
        self.world["nodes"] = idle_view(task={"id": 1})
        code, text = self.ladder("run", "odm-aukerman")
        self.assertEqual(code, 2, text)
        self.assertIn("something else is running", text)
        self.assertEqual(self.world["posts"], [])

    def test_missing_files_say_how_to_fetch(self):
        shutil.rmtree(self.root / "data")
        code, text = self.ladder("check", "odm-aukerman")
        self.assertEqual(code, 2, text)
        self.assertIn("curl -L", text)


if __name__ == "__main__":
    unittest.main()
