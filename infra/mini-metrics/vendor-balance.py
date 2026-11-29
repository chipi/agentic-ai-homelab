#!/usr/bin/env python3
"""Credit left on the vendors paid directly -> Prometheus text (openrouter-spend.sh pushes it).

Only vendors whose documented balance endpoint takes the same API key the gateway calls with:
  DeepSeek  GET https://api.deepseek.com/user/balance       (api-docs.deepseek.com/api/get-user-balance)
  Kimi      GET https://api.moonshot.ai/v1/users/me/balance (platform.moonshot.ai/docs/api/balance)
Z.ai documents none; Alibaba's (BSS QueryAccountBalance) needs an AccessKey, not the DashScope key.
Keys are read from the LiteLLM stack's .env (the *_API_KEY_BAKEOFF one first, the plain one after),
never printed. A vendor that fails is skipped, so VictoriaMetrics keeps its last sample.

  vendor_balance_amount{vendor, currency, kind}   absolute, in the vendor's own currency
    kind="available" is the headline (what a call can still spend); DeepSeek adds granted and
    topped_up, Kimi adds voucher and cash (cash goes negative when the account owes money).
"""
import json, os, sys, urllib.request

LABELS = 'service="openrouter-spend",environment="operations"'
ENV_KEYS = {"deepseek": ("DEEPSEEK_API_KEY_BAKEOFF", "DEEPSEEK_API_KEY"),
            "moonshotai": ("MOONSHOT_API_KEY_BAKEOFF", "MOONSHOT_API_KEY")}
URLS = {"deepseek": "https://api.deepseek.com/user/balance",
        "moonshotai": "https://api.moonshot.ai/v1/users/me/balance"}


def parse_deepseek(d):
    # one entry per currency (CNY or USD); amounts are strings
    out = []
    for b in d["balance_infos"]:
        for kind, f in (("available", "total_balance"), ("granted", "granted_balance"), ("topped_up", "topped_up_balance")):
            out.append((b["currency"], kind, float(b[f])))
    return out


def parse_moonshot(d):
    if d.get("code") != 0 or not d.get("status"):
        raise ValueError("moonshot balance: code %r" % d.get("code"))
    x = d["data"]
    return [("USD", k, float(x[f])) for k, f in (("available", "available_balance"), ("voucher", "voucher_balance"), ("cash", "cash_balance"))]


PARSERS = {"deepseek": parse_deepseek, "moonshotai": parse_moonshot}


def lines(vendor, rows):
    return ['vendor_balance_amount{vendor="%s",currency="%s",kind="%s",%s} %s' % (vendor, cur, kind, LABELS, v) for cur, kind, v in rows]


def read_env(path):
    env = {}
    try:
        for ln in open(path):
            k, s, v = ln.strip().partition("=")
            if s and not k.startswith("#"):
                env[k] = v.strip().strip("'\"")
    except OSError:
        pass
    return env


def main(env_path):
    env = read_env(env_path)
    for vendor, names in ENV_KEYS.items():
        key = next((env[n] for n in names if env.get(n)), "")
        if not key:
            continue
        try:
            req = urllib.request.Request(URLS[vendor], headers={"Authorization": "Bearer " + key})
            d = json.load(urllib.request.urlopen(req, timeout=15))
            print("\n".join(lines(vendor, PARSERS[vendor](d))))
        except Exception as e:  # key rejected, network, a changed shape: skip, keep the last sample
            print("vendor-balance: %s skipped: %s" % (vendor, type(e).__name__), file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "litellm", ".env"))
