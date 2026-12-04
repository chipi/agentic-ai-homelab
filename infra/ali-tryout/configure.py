"""Write the Alibaba-plan models into claude-gw's picker, opencode and pi, from models.json (run by install.sh).

Each harness file is backed up once per run (<file>.bak-ali-tryout) before it changes; only the `alibaba` provider
(opencode, pi) and claude-gw's own files are written, everything else in them is kept."""

import json
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
DIR = HOME / ".config" / "ali-tryout"
BASE = sys.argv[1]  # the LiteLLM base URL, without /v1
spec = json.loads((HERE / "models.json").read_text())
models = spec["models"]
KEYCMD = f"!cat {DIR / 'litellm.key'}"


def backup(p: Path) -> None:
    if p.exists():
        shutil.copy2(p, p.with_name(p.name + ".bak-ali-tryout"))


def write_json(p: Path, d: dict) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")


# claude-gw: its env, picker and helper
(DIR / "env").write_text(f"base_url={BASE}\ndefault={spec['default']}\n")
write_json(DIR / "claude-gw-settings.json", {"modelPicker": {"replaceBuiltInOptions": True, "options": [
    {"model": m["alias"], "label": m["label"], "description": "Alibaba token plan, via the homelab LiteLLM"}
    for m in models]}})
guard = DIR / "restore_model.py"
guard.unlink(missing_ok=True)
guard.symlink_to(HERE / "restore_model.py")
print(f"claude-gw: {len(models)} models in its picker")

# opencode: an `alibaba` provider (Anthropic protocol through LiteLLM, as the existing `homelab` provider)
oc = HOME / ".config" / "opencode" / "opencode.json"
if oc.parent.exists():
    d = json.loads(oc.read_text()) if oc.exists() else {"$schema": "https://opencode.ai/config.json"}
    backup(oc)
    d.setdefault("provider", {})["alibaba"] = {
        "npm": "@ai-sdk/anthropic",
        "name": "Alibaba token plan (homelab LiteLLM)",
        "options": {"baseURL": f"{BASE}/v1", "apiKey": f"{{file:{DIR / 'litellm.key'}}}"},
        "models": {m["alias"]: {"name": m["label"], "limit": {"context": 131072, "output": 16384}, "tool_call": True}
                   for m in models}}
    write_json(oc, d)
    print(f"opencode: provider alibaba, {len(models)} models ({oc})")
else:
    print("opencode: not installed here (no ~/.config/opencode), skipped")

# pi: an `alibaba` provider in models.json (OpenAI protocol through LiteLLM)
pi = HOME / ".pi" / "agent" / "models.json"
if pi.parent.exists():
    d = json.loads(pi.read_text()) if pi.exists() else {}
    backup(pi)
    d.setdefault("providers", {})["alibaba"] = {
        "baseUrl": f"{BASE}/v1", "api": "openai-completions", "apiKey": KEYCMD,
        "models": [{"id": m["alias"], "name": m["label"]} for m in models]}
    write_json(pi, d)
    print(f"pi: provider alibaba, {len(models)} models ({pi})")
else:
    print("pi: not installed here (no ~/.pi/agent), skipped")
