"""Tests for verify.py's --release resolution: `python3 -m unittest test_verify` from this directory.

A Close Listening deploy is a release (chipi/closelistening-integration releases/<id>.json). Every
service stamps service.version with sha-<the release's public ref> (deploy-player.yml and
deploy-operator.yml set PODCAST_RELEASE from it); on 2026-12-23 prod's player-api, player-mcp,
player-obs, podcast-api and podcast-pipeline traces all carried sha-c9103c1 under release 7a6f5cf.
"""

from __future__ import annotations

import json
import subprocess
import unittest
from unittest import mock

import verify

RELEASE = {
    "schema": 1,
    "release": "7a6f5cf",
    "refs": {
        "public": "c9103c1e2507a5f67b2b9256fda597ba8339242d",
        "common": "e6acad0e7d4debcae5e1a5839f718f956c8d3eba",
        "player": "79e417812d39f601b8af5cb63a238f8f75c43932",
    },
}


def gh(stdout="", returncode=0, stderr=""):
    return subprocess.CompletedProcess(["gh"], returncode, stdout=stdout, stderr=stderr)


class ResolveRelease(unittest.TestCase):
    def test_a_release_id_resolves_to_the_public_ref_the_services_stamp(self):
        with mock.patch.object(verify.subprocess, "run", return_value=gh(json.dumps(RELEASE))) as run:
            got = verify.resolve_release(verify.PROFILES["closelistening"], "7a6f5cf")
        self.assertEqual(got, "sha-c9103c1")
        args = run.call_args[0][0]
        self.assertIn("repos/chipi/closelistening-integration/contents/releases/7a6f5cf.json", args)

    def test_an_image_tag_is_used_as_given(self):
        with mock.patch.object(verify.subprocess, "run") as run:
            got = verify.resolve_release(verify.PROFILES["closelistening"], "sha-c9103c1")
        self.assertEqual(got, "sha-c9103c1")
        run.assert_not_called()

    def test_a_project_without_release_files_uses_the_value_as_given(self):
        with mock.patch.object(verify.subprocess, "run") as run:
            got = verify.resolve_release(verify.PROFILES["orrery"], "7a6f5cf")
        self.assertEqual(got, "7a6f5cf")
        run.assert_not_called()

    def test_an_unreadable_release_file_stops_the_check(self):
        with mock.patch.object(verify.subprocess, "run", return_value=gh(returncode=1, stderr="HTTP 404")):
            with self.assertRaises(SystemExit) as e:
                verify.resolve_release(verify.PROFILES["closelistening"], "1234567")
        self.assertIn("DEPLOY-VERIFY: FAIL", str(e.exception.code))
        self.assertIn("HTTP 404", str(e.exception.code))

    def test_a_release_file_without_the_stamped_ref_stops_the_check(self):
        broken = {**RELEASE, "refs": {"player": RELEASE["refs"]["player"]}}
        with mock.patch.object(verify.subprocess, "run", return_value=gh(json.dumps(broken))):
            with self.assertRaises(SystemExit) as e:
                verify.resolve_release(verify.PROFILES["closelistening"], "7a6f5cf")
        self.assertIn("refs.public", str(e.exception.code))

    def test_compare_checks_the_resolved_stamp(self):
        argv = ["verify.py", "compare", "--project", "closelistening", "--release", "7a6f5cf",
                "--since", "2026-12-23T10:00:00Z"]
        with mock.patch.object(verify.sys, "argv", argv), \
                mock.patch.object(verify.subprocess, "run", return_value=gh(json.dumps(RELEASE))), \
                mock.patch.object(verify, "compare") as compare, \
                mock.patch.object(verify, "results", [True]), \
                self.assertRaises(SystemExit):
            verify.main()
        self.assertEqual(compare.call_args[0][2], "sha-c9103c1")


if __name__ == "__main__":
    unittest.main()
