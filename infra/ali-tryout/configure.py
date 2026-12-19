"""Write the Alibaba-plan models and subagent roles into claude-gw, opencode, pi, dsh, Qwen Code, Crush and goose, from
models.json and agents/*.md (run by install.sh).

Each harness file the operator may also edit is backed up once per run (<file>.bak-ali-tryout) before it changes; only
the `alibaba` provider (opencode, pi), our own entries (Qwen Code, Crush) and files named ali-* or claude-gw's own are
written, everything else in them is kept. A harness that is not installed here is skipped with a message."""

import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
DIR = HOME / ".config" / "ali-tryout"
BASE = sys.argv[1]  # the LiteLLM base URL, without /v1
spec = json.loads((HERE / "models.json").read_text())
models = spec["models"]
default = spec["default"]
roles = {k: v for k, v in spec["roles"].items() if k != "_"}
KEYFILE = DIR / "litellm.key"
KEYCMD = f"!cat {KEYFILE}"
ENVKEY = "ALI_TRYOUT_KEY"  # the variable the wrappers fill from the key file for tools that read a key from the environment
CONTEXT, MAXOUT = 131072, 65536  # CONTEXT: the fallback window for a model models.json does not give one; a harness
# treats it as a request ceiling, so it stays conservative and nothing guesses a ceiling high. MAXOUT: the output the
# gateway does not cap (it accepted max_tokens=2097152), so this is our policy; 16,384 killed two turns to reasoning
# alone, and at 65,536 every request still sits 65,536 tokens inside its model's verified ceiling.


def ctx_of(m: dict) -> int:
    """The window to declare for a model: its own verified ceiling (models.json `context`), else the fallback."""
    return m.get("context", CONTEXT)
SEARCH_DIRS = [HOME / ".local" / "bin", Path("/opt/homebrew/bin"), Path("/usr/local/bin"), HOME / ".opencode" / "bin"]

labels = {m["alias"]: m["label"] for m in models}
for r, v in roles.items():
    assert v["alias"] in labels, f"role {r}: {v['alias']} is not in models"
    assert (HERE / "agents" / f"{r}.md").is_file(), f"agents/{r}.md is missing"


def tier_alias(tier: str) -> str:
    found = {v["alias"] for v in roles.values() if v["claude_tier"] == tier} or ({spec["claude_tiers"][tier]} if tier in spec.get("claude_tiers", {}) else set())
    assert len(found) == 1, f"claude-gw maps one model to the {tier} tier, the roles name {sorted(found)}"
    return found.pop()


def find_tool(name: str) -> str | None:
    found = shutil.which(name)
    if found:
        return found
    for d in SEARCH_DIRS:
        if os.access(d / name, os.X_OK):
            return str(d / name)
    return None


def backup(p: Path) -> None:
    if p.exists():
        shutil.copy2(p, p.with_name(p.name + ".bak-ali-tryout"))


def write_json(p: Path, d: dict) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(d, indent=2, ensure_ascii=False) + "\n")


def write_text(p: Path, s: str) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(s)


def link(target: Path, at: Path) -> None:
    at.parent.mkdir(parents=True, exist_ok=True)
    at.unlink(missing_ok=True)
    at.symlink_to(target)


def prompt(role: str, advisor: str) -> str:
    return (HERE / "agents" / f"{role}.md").read_text().strip().replace("{{advisor}}", advisor) + "\n"


def q(s: str) -> str:
    return json.dumps(s, ensure_ascii=False)  # a JSON string is a valid YAML double-quoted scalar


def can(role: str, tool: str) -> bool:
    return tool in roles[role]["tools"]


def frontmatter(fields: list[str], body: str) -> str:
    return "---\n" + "\n".join(fields) + "\n---\n" + body


# claude-gw: its env, picker, tier models and session agents
tiers = {t: tier_alias(t) for t in ("opus", "haiku", "fable")}
# Claude Code takes one context window per process (CLAUDE_CODE_MAX_CONTEXT_TOKENS), while its picker offers every model
# here and /model can switch to any of them mid-session. The value must be safe for whichever is running, so it is the
# smallest verified window in the list: every request then stays inside every ceiling at once, and a harness that
# compacts from it (it does) never overruns. It is derived here, not written in the wrapper, so re-probing models.json
# moves it. 983,616 today, against the 131,072 every model used to share.
GW_CONTEXT = min(ctx_of(m) for m in models)
(DIR / "env").write_text(f"base_url={BASE}\ndefault={default}\nopus={tiers['opus']}\nhaiku={tiers['haiku']}\nfable={tiers['fable']}\nmax_context={GW_CONTEXT}\n")
# The fable tier as a setting of this launch, not only an export of the wrapper: user settings env outranks a process
# export, and ~/.claude/settings.json pins fable to Anthropic for plain `claude` (2026-12-19), so the gateway mapping
# must come from --settings, which outranks user settings.
write_json(DIR / "claude-gw-settings.json", {"env": {"ANTHROPIC_DEFAULT_FABLE_MODEL": tiers["fable"]}, "modelPicker": {"replaceBuiltInOptions": True, "options": [
    {"model": m["alias"], "label": m["label"], "description": "Alibaba token plan, via the homelab LiteLLM"}
    for m in models]}})
CLAUDE_TOOLS = {"read": ["Read"], "grep": ["Grep"], "glob": ["Glob"], "bash": ["Bash"], "edit": ["Edit"],
                "write": ["Write"], "advisor": ["Agent(advisor)"]}
write_json(DIR / "claude-gw-agents.json", {
    r: {"description": v["description"], "prompt": prompt(r, "advisor"), "model": v["claude_tier"],
        "tools": [t for k in v["tools"] for t in CLAUDE_TOOLS[k]]}
    for r, v in roles.items() if v.get("claude_override")})
guard = DIR / "restore_model.py"
guard.unlink(missing_ok=True)
guard.symlink_to(HERE / "restore_model.py")
print(f"claude-gw: {len(models)} models in its picker; opus tier {tiers['opus']}, haiku tier {tiers['haiku']}, fable tier {tiers['fable']}, "
      f"session agents: {', '.join(r for r, v in roles.items() if v.get('claude_override'))}")

# opencode: an `alibaba` provider (Anthropic protocol through LiteLLM, as the existing `homelab` provider) and ali-<role> agents
oc = HOME / ".config" / "opencode" / "opencode.json"
if oc.parent.exists():
    d = json.loads(oc.read_text()) if oc.exists() else {"$schema": "https://opencode.ai/config.json"}
    backup(oc)
    d.setdefault("provider", {})["alibaba"] = {
        "npm": "@ai-sdk/anthropic",
        "name": "Alibaba token plan (homelab LiteLLM)",
        "options": {"baseURL": f"{BASE}/v1", "apiKey": f"{{file:{KEYFILE}}}"},
        "models": {m["alias"]: {"name": m["label"], "limit": {"context": ctx_of(m), "output": MAXOUT}, "tool_call": True}
                   for m in models}}
    write_json(oc, d)
    print(f"opencode: provider alibaba, {len(models)} models ({oc})")
    # 2.x reads a `permissions:` list (action, resource, effect); 1.x a `permission:` map keyed by tool name and
    # ignores the list (opencode 1.18.33 on the MacBook Pro let ali-planner write and run bash, 2026-12-04)
    oc_bin = find_tool("opencode")
    ver = subprocess.run([oc_bin, "--version"], capture_output=True, text=True, timeout=30).stdout if oc_bin else ""
    major = int(m.group(1)) if (m := re.search(r"(\d+)\.\d+", ver)) else 2
    for r, v in roles.items():
        if major < 2:
            perm = ["permission:"]
            if not can(r, "bash"):  # everything off, its own tools back on (an MCP server's shell is a tool too)
                perm.append('  "*": deny')
                perm += [f"  {a}: allow" for a in ("read", "grep", "glob", "list")
                         if can(r, "glob" if a == "list" else a)]
                perm.append("  bash: deny")
            if not (can(r, "edit") or can(r, "write")):
                perm.append("  edit: deny")
            perm += ["  task:", '    "*": deny'] + (['    "ali-advisor": allow'] if can(r, "advisor") else [])
            write_text(oc.parent / "agents" / f"ali-{r}.md", frontmatter(
                [f"description: {q(v['description'])}", "mode: subagent", f"model: alibaba/{v['alias']}"] + perm,
                prompt(r, "ali-advisor")))
            continue
        rules = []
        if not can(r, "bash"):
            # a shell denial does not cover an MCP server's tools (lean-ctx's shell wrote a file for the planner), so a
            # role without a shell gets everything denied and its own tools allowed back
            rules.append(("*", "*", "deny"))
            rules += [(a, "*", "allow") for a in ("read", "grep", "glob") if can(r, a)]
        for action, tools in (("edit", ("edit", "write")), ("shell", ("bash",))):
            if not any(can(r, t) for t in tools):
                rules.append((action, "*", "deny"))
        rules.append(("subagent", "*", "deny"))
        if can(r, "advisor"):
            rules.append(("subagent", "ali-advisor", "allow"))  # the last matching rule wins
        perms = ["permissions:"] + [f'  - action: {q(a)}\n    resource: {q(res)}\n    effect: {e}' for a, res, e in rules]
        write_text(oc.parent / "agents" / f"ali-{r}.md", frontmatter(
            [f"description: {q(v['description'])}", "mode: subagent", f"model: alibaba/{v['alias']}"] + perms,
            prompt(r, "ali-advisor")))
    print(f"opencode {major}.x: {len(roles)} subagents ali-<role> ({oc.parent / 'agents'})")
else:
    print("opencode: not installed here (no ~/.config/opencode), skipped")

# pi: an `alibaba` provider in models.json (OpenAI protocol through LiteLLM), its subagent extension, ali-<role> agents
pi = HOME / ".pi" / "agent" / "models.json"
if pi.parent.exists():
    d = json.loads(pi.read_text()) if pi.exists() else {}
    backup(pi)
    d.setdefault("providers", {})["alibaba"] = {
        "baseUrl": f"{BASE}/v1", "api": "openai-completions", "apiKey": KEYCMD,
        "models": [{"id": m["alias"], "name": m["label"], "contextWindow": ctx_of(m), "maxTokens": MAXOUT} for m in models]}
    write_json(pi, d)
    print(f"pi: provider alibaba, {len(models)} models ({pi})")
    # every pi on PATH in order, since the first can be a wrapper with no examples beside it (cmux puts a shim first
    # on the MacBook Pro), then the global npm root
    starts = []
    for d in os.environ.get("PATH", "").split(os.pathsep) + [str(p) for p in SEARCH_DIRS]:
        cand = Path(d) / "pi"
        if not os.access(cand, os.X_OK):
            continue
        if cand.resolve().name == "mise":  # a mise shim: the examples sit by the real binary
            real = subprocess.run(["mise", "which", "pi"], capture_output=True, text=True).stdout.strip()
            if not real:
                continue
            cand = Path(real)
        starts.append(cand.resolve().parent)
    if shutil.which("npm"):
        root = subprocess.run(["npm", "root", "-g"], capture_output=True, text=True).stdout.strip()
        if root:
            starts.append(Path(root))
    ext = None
    for start in starts:
        if ext:
            break
        for up in [start, *start.parents][:6]:
            for sub in ("", "@earendil-works/pi-coding-agent/", "lib/node_modules/@earendil-works/pi-coding-agent/", "node_modules/@earendil-works/pi-coding-agent/",
                        "libexec/lib/node_modules/@earendil-works/pi-coding-agent/"):
                cand = up / sub / "examples" / "extensions" / "subagent"
                if (cand / "index.ts").is_file() and (cand / "agents.ts").is_file():
                    ext = cand
                    break
            if ext:
                break
    if ext:
        for f in ("index.ts", "agents.ts"):
            link(ext / f, pi.parent / "extensions" / "subagent" / f)
        PI_TOOLS = {"read": ["read"], "grep": ["grep"], "glob": ["find", "ls"], "bash": ["bash"], "edit": ["edit"],
                    "write": ["write"], "advisor": []}
        for r, v in roles.items():
            tools = [t for k in v["tools"] for t in PI_TOOLS[k]]
            write_text(pi.parent / "agents" / f"ali-{r}.md", frontmatter(
                [f"name: ali-{r}", f"description: {q(v['description'])}", f"tools: {', '.join(tools)}",
                 f"model: alibaba/{v['alias']}"], prompt(r, "ali-advisor")))
        print(f"pi: subagent extension from {ext}, {len(roles)} agents ali-<role> ({pi.parent / 'agents'})")
    else:
        print("pi: its subagent extension example was not found next to the pi binary, no subagent roles written")
else:
    print("pi: not installed here (no ~/.pi/agent), skipped")

# dsh: an overlay with the provider and default model, loaded by the dsh-ali wrapper only (plain `dsh` stays on DeepSeek)
if find_tool("dsh"):
    rows = "".join(
        f"          - id: {q(m['alias'])}\n            name: {q(m['label'])}\n"
        f"            contextWindow: {ctx_of(m)}\n            maxTokens: {MAXOUT}\n" for m in models)
    # every shipped profile mounts the pi-ai adapter as `llm-pi-ai`: the overlay adds a route to its providers
    write_text(DIR / "dsh-alibaba.patch.yml", f"""- id: llm-pi-ai
  config:
    providers:
      alibaba:
        displayName: {q("Alibaba token plan (homelab LiteLLM)")}
        apiKeyEnv: {ENVKEY}
        api: openai-completions
        baseURL: {q(BASE + "/v1")}
        compat:
          supportsDeveloperRole: false
          maxTokensField: max_tokens
        models:
{rows}- id: agent-default-model
  config:
    provider: alibaba
    model: {q(default)}
""")
    print(f"dsh: overlay with provider alibaba, {len(models)} models ({DIR / 'dsh-alibaba.patch.yml'}), use dsh-ali; no subagent roles")
else:
    print("dsh: not installed here, skipped")

# Qwen Code: openai-protocol routes in ~/.qwen/settings.json (the key comes from the environment, never the file) and ali-<role> agents
if find_tool("qwen"):
    qs = HOME / ".qwen" / "settings.json"
    d = json.loads(qs.read_text()) if qs.exists() else {"$version": 4}
    backup(qs)
    kept = [e for e in d.setdefault("modelProviders", {}).get("openai", []) if e.get("envKey") != ENVKEY]
    d["modelProviders"]["openai"] = kept + [
        {"id": m["alias"], "name": m["label"], "baseUrl": f"{BASE}/v1", "envKey": ENVKEY,
         "generationConfig": {"contextWindowSize": ctx_of(m)}} for m in models]
    write_json(qs, d)
    QWEN_TOOLS = {"read": ["read_file"], "grep": ["grep_search"], "glob": ["glob", "list_directory"],
                  "bash": ["run_shell_command"], "edit": ["edit"], "write": ["write_file"], "advisor": ["agent"]}
    for r, v in roles.items():
        tools = "\n".join(f"  - {t}" for k in v["tools"] for t in QWEN_TOOLS[k])
        write_text(qs.parent / "agents" / f"ali-{r}.md", frontmatter(
            [f"name: ali-{r}", f"description: {q(v['description'])}", f"model: openai:{v['alias']}", "tools:", tools],
            prompt(r, "ali-advisor")))
    print(f"qwen: {len(models)} openai routes ({qs}), {len(roles)} subagents ali-<role> ({qs.parent / 'agents'}), use qwen-ali")
else:
    print("qwen: not installed here, skipped")

# Crush: a marked block in crushrc; the key is read from the file when crush starts
if find_tool("crush"):
    rc = HOME / ".config" / "crush" / "crushrc"
    begin, end = "# >>> ali-tryout (infra/ali-tryout/configure.py) >>>", "# <<< ali-tryout <<<"
    block = [begin,
             f'provider add alibaba-plan --name {shlex.quote("Alibaba token plan (homelab LiteLLM)")} --type completions '
             f'--base-url {shlex.quote(BASE + "/v1")} --api-key "$(cat {shlex.quote(str(KEYFILE))})" --flat-rate true']
    for m in models:
        block.append(f'model add alibaba-plan/{m["alias"]} --name {shlex.quote(m["label"])} '
                     f'--context-window {ctx_of(m)} --default-max-tokens {MAXOUT}')
    block += [f"model large alibaba-plan/{default}", f"model small alibaba-plan/{default}", end]
    old = rc.read_text() if rc.exists() else ""
    backup(rc)
    old = re.sub(re.escape(begin) + r".*?" + re.escape(end) + r"\n?", "", old, flags=re.S)
    write_text(rc, old + ("\n" if old and not old.endswith("\n") else "") + "\n".join(block) + "\n")
    print(f"crush: provider alibaba-plan, {len(models)} models, large/small {default} ({rc}); no subagent roles")
else:
    print("crush: not installed here, skipped")

# goose: a custom provider whose key comes from a command (cat), and the roles as recipes for its delegate tool
if find_tool("goose"):
    gd = HOME / ".config" / "goose"
    write_json(gd / "custom_providers" / "alibaba_plan.json", {
        "name": "alibaba_plan", "engine": "openai", "display_name": "Alibaba token plan (homelab LiteLLM)",
        "description": "The Alibaba token plan's models behind the homelab LiteLLM",
        "base_url": f"{BASE}/v1/chat/completions", "requires_auth": True, "supports_streaming": True,
        "auth": {"command": "/bin/cat", "args": [str(KEYFILE)], "refresh_interval": 3600, "timeout_seconds": 10},
        "models": [{"name": m["alias"], "context_limit": ctx_of(m)} for m in models]})
    for r, v in roles.items():
        indented = "".join(f"  {ln}\n" if ln.strip() else "\n" for ln in prompt(r, "ali-advisor").splitlines())
        write_text(DIR / "goose-recipes" / f"ali-{r}.yaml", f"""id: ali-{r}
version: 1.0.0
title: {q("ali-" + r)}
description: {q(v["description"])}
instructions: |
{indented}extensions:
  - type: builtin
    name: developer
    display_name: Developer
    timeout: 300
    bundled: true
settings:
  goose_provider: alibaba_plan
  goose_model: {q(v["alias"])}
""")
    print(f"goose: provider alibaba_plan, {len(models)} models ({gd / 'custom_providers'}), {len(roles)} recipes ali-<role> "
          f"({DIR / 'goose-recipes'}), use goose-ali")
else:
    print("goose: not installed here, skipped")
