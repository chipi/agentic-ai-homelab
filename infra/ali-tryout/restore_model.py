"""claude-gw helper: `save` records the global default model (or its absence) before a gateway session;
`restore` puts it back if the session's /model picker (Enter) left a gateway model as the global default,
which plain `claude` (the Anthropic subscription) can't use. Usage: restore_model.py save|restore STATEFILE"""
import json
import sys
from pathlib import Path

SETTINGS = Path.home() / ".claude" / "settings.json"
GATEWAY_PREFIXES = ("ali-", "bakeoff-", "dgx-coder-next")
mode, state = sys.argv[1], Path(sys.argv[2])
d = json.loads(SETTINGS.read_text()) if SETTINGS.exists() else {}
if mode == "save":
    state.write_text(json.dumps({"had": "model" in d, "model": d.get("model")}))
    sys.exit(0)
s = json.loads(state.read_text()) if state.exists() else {"had": False, "model": None}
cur = d.get("model")
if isinstance(cur, str) and cur.startswith(GATEWAY_PREFIXES):
    if s["had"]:
        d["model"] = s["model"]
    else:
        d.pop("model", None)
    SETTINGS.write_text(json.dumps(d, indent=2) + "\n")
    print(f"claude-gw: put the global default model back ({s['model'] if s['had'] else 'unset'}); "
          f"the session had set it to {cur}", file=sys.stderr)
state.unlink(missing_ok=True)
