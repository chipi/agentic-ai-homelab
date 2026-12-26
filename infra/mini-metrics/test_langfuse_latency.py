#!/usr/bin/env python3
"""Fixture rows have the shape Langfuse 3.225.11's metrics API returned on the mini (2026-11-29).
Run: python3 infra/mini-metrics/test_langfuse_latency.py"""
import datetime, importlib.util, os, tempfile, unittest

spec = importlib.util.spec_from_file_location("ll", os.path.join(os.path.dirname(__file__), "langfuse-latency.py"))
ll = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ll)

ROWS = [
    {"providedModelName": "hosted_vllm/NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4", "name": "kg", "count_count": 139, "p50_latency": 20494, "p95_latency": 27319.4},
    {"providedModelName": "NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4", "name": "litellm-pass_through_endpoint", "count_count": 183, "p50_latency": 70, "p95_latency": 133.7},
    {"providedModelName": None, "name": "orphan", "count_count": 2, "p50_latency": 1, "p95_latency": 2},
    {"providedModelName": 'm"x', "name": "gi", "count_count": 5, "p50_latency": 1000, "p95_latency": None},
]


class T(unittest.TestCase):
    def test_lines_seconds_and_labels(self):
        out = ll.lines("podcast-prod", "24h", ROWS)
        lab = 'project="podcast-prod",model="hosted_vllm/NVFP4/Qwen3-30B-A3B-Instruct-2507-FP4",stage="kg",window="24h",' + ll.LABELS
        self.assertIn("langfuse_generation_calls{%s} 139" % lab, out)
        self.assertIn('langfuse_generation_latency_seconds{%s,quantile="0.5"} 20.494' % lab, out)
        self.assertIn('langfuse_generation_latency_seconds{%s,quantile="0.95"} 27.319' % lab, out)

    def test_pass_through_and_modelless_rows_left_out(self):
        out = "\n".join(ll.lines("p", "7d", ROWS))
        self.assertNotIn("pass_through", out)
        self.assertNotIn("orphan", out)

    def test_missing_quantile_skipped_and_quotes_escaped(self):
        out = [l for l in ll.lines("p", "7d", ROWS) if 'stage="gi"' in l]
        self.assertEqual(len(out), 2, out)  # calls and p50, no p95
        self.assertTrue(all('model="m\\"x"' in l for l in out), out)

    def test_backfill_timestamps_each_window_over_its_length(self):
        calls, real, projects = [], ll.fetch, ll.PROJECTS
        ll.fetch = lambda p, k, days, t: calls.append((days, t)) or ROWS[:1]
        ll.PROJECTS = {"p": "x"}  # one project, so the counts below are per window, however many PROJECTS are configured
        import io, contextlib
        buf = io.StringIO()
        try:
            with contextlib.redirect_stdout(buf):
                ll.backfill(step_min=60)
        finally:
            ll.fetch, ll.PROJECTS = real, projects
        per = {d: sum(1 for x, _ in calls if x == d) for d in ll.WINDOWS.values()}
        self.assertEqual(per, {1: 24, 7: 168, 30: 720})
        first = buf.getvalue().splitlines()[0]
        ts = int(first.rsplit(" ", 1)[1])
        self.assertEqual(ts, int(calls[0][1].timestamp() * 1000))
        self.assertTrue(first.startswith("langfuse_generation_calls{"), first)

    def test_query_window_and_generation_filter(self):
        now = datetime.datetime(2026, 11, 29, 12, 0, tzinfo=datetime.timezone.utc)
        q = ll.query(7, now)
        self.assertEqual((q["fromTimestamp"], q["toTimestamp"]), ("2026-11-22T12:00:00Z", "2026-11-29T12:00:00Z"))
        self.assertEqual(q["filters"][0]["value"], "GENERATION")
        self.assertEqual([d["field"] for d in q["dimensions"]], ["providedModelName", "name"])

    def test_read_env(self):
        with tempfile.NamedTemporaryFile("w", suffix=".env", delete=False) as f:
            f.write('# c\nexport LANGFUSE_PUBLIC_KEY="pk-1"\nLANGFUSE_SECRET_KEY=sk-2\n')
        try:
            self.assertEqual(ll.read_env(f.name), {"LANGFUSE_PUBLIC_KEY": "pk-1", "LANGFUSE_SECRET_KEY": "sk-2"})
        finally:
            os.unlink(f.name)


if __name__ == "__main__":
    unittest.main()
