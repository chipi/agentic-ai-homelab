#!/usr/bin/env python3
"""Fixtures have the response shapes in the vendors' docs. Run: python3 infra/mini-metrics/test_vendor_balance.py"""
import importlib.util, os, tempfile, unittest

spec = importlib.util.spec_from_file_location("vb", os.path.join(os.path.dirname(__file__), "vendor-balance.py"))
vb = importlib.util.module_from_spec(spec)
spec.loader.exec_module(vb)

DEEPSEEK = {"is_available": True, "balance_infos": [{"currency": "CNY", "total_balance": "110.00", "granted_balance": "10.00", "topped_up_balance": "100.00"}]}
MOONSHOT = {"code": 0, "data": {"available_balance": 49.58894, "voucher_balance": 46.58893, "cash_balance": 3.00001}, "scode": "0x0", "status": True}


class T(unittest.TestCase):
    def test_deepseek(self):
        r = vb.parse_deepseek(DEEPSEEK)
        self.assertEqual(r[0], ("CNY", "available", 110.0))
        self.assertEqual({k for _, k, _ in r}, {"available", "granted", "topped_up"})

    def test_deepseek_two_currencies(self):
        d = {"balance_infos": DEEPSEEK["balance_infos"] + [dict(DEEPSEEK["balance_infos"][0], currency="USD")]}
        self.assertEqual({c for c, _, _ in vb.parse_deepseek(d)}, {"CNY", "USD"})

    def test_moonshot(self):
        self.assertEqual(vb.parse_moonshot(MOONSHOT)[0], ("USD", "available", 49.58894))

    def test_moonshot_error_code_raises(self):
        with self.assertRaises(ValueError):
            vb.parse_moonshot({"code": 1, "status": False})

    def test_lines(self):
        s = vb.lines("deepseek", vb.parse_deepseek(DEEPSEEK))[0]
        self.assertTrue(s.startswith('vendor_balance_amount{vendor="deepseek",currency="CNY",kind="available",service="openrouter-spend"'))
        self.assertTrue(s.endswith("} 110.0"))

    def test_env_prefers_bakeoff_and_skips_comments(self):
        with tempfile.NamedTemporaryFile("w", suffix=".env", delete=False) as f:
            f.write("# DEEPSEEK_API_KEY=no\nDEEPSEEK_API_KEY=a\nDEEPSEEK_API_KEY_BAKEOFF='b'\n")
        env = vb.read_env(f.name)
        os.unlink(f.name)
        self.assertEqual(next(env[n] for n in vb.ENV_KEYS["deepseek"] if env.get(n)), "b")
        self.assertEqual(vb.read_env("/nonexistent"), {})


if __name__ == "__main__":
    unittest.main()
