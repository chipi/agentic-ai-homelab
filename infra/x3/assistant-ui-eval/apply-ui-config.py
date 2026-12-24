#!/usr/bin/env python3
"""Apply the assistant's configuration to both evaluation UIs, from files in this directory.

Single sources:
- system-prompt.txt — the system prompt ({{DATE}} becomes each UI's date variable);
- infra/homelab-home/config/openapi.json — the status tool (GET https://hub.tail6d0ed4.ts.net/status.json).

LibreChat: a "Homelab assistant" agent (the prompt as its instructions, model `assistant` on the Homelab
gateway, all Grafana MCP tools, and the hub status as an OpenAPI action); librechat.yaml gets the actions
allowlist for the hub and a default model spec that opens on that agent (rewritten between the markers
below), and the container is restarted when that block changed.
Open WebUI: the `assistant` model's system prompt and its default tools (the Grafana MCP server and the
hub status OpenAPI server), both tool servers registered.

Both are driven through their APIs as the operator's account (~/assistant-ui-eval-accounts.env).
Run on the X3 from this directory: ./apply-ui-config.py. Idempotent.
"""
import json
import os
import subprocess
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
PROMPT = open(os.path.join(HERE, "system-prompt.txt")).read().strip()
CHAT_PROMPT = open(os.path.join(HERE, "chat-prompt.txt")).read().strip()   # the "Chat" model (Open WebUI)
SPECS_DIR = os.path.join(HERE, "..", "..", "homelab-home")
SPEC_TEXT = open(os.path.join(SPECS_DIR, "openapi.json")).read()
SPEC = json.loads(SPEC_TEXT)
GT_SPEC_TEXT = open(os.path.join(SPECS_DIR, "glitchtip-openapi.json")).read()
GT_SPEC = json.loads(GT_SPEC_TEXT)
GT = "glitchtip.tail6d0ed4.ts.net"
GT_ADDR = "100.121.204.22"           # GlitchTip's tailnet address (SSRF guard)
# the read-only GlitchTip token (GlitchTip token "assistant chat read-only": event/project/org read)
ENV = dict(l.strip().split("=", 1) for l in open(os.path.join(HERE, ".env")) if "=" in l and not l.startswith("#"))
GT_TOKEN = ENV["ASSISTANT_GLITCHTIP_TOKEN"]
# The second brain's three read-only MCP servers (the Slack agent's own, on the mini), through
# second-brain.tail6d0ed4.ts.net; each checks its own bearer token (copied from the mini into .env).
SB = "second-brain.tail6d0ed4.ts.net"
SB_SERVERS = [("library", "/mcp", "SB_LIBRARY_TOKEN", "Second brain library", "the operator's notes, papers and saved articles: search, read"),
              ("docs", "/mcp/case1-docs", "SB_DOCS_TOKEN", "Second brain docs", "the operator's Google Drive meeting notes and Docs: search, read"),
              ("tasks", "/mcp/case1-tasks", "SB_TASKS_TOKEN", "Second brain tasks", "the operator's Google Tasks: list")]
# The operator's products' public MCP servers, each added only once its token is in .env: Close Listening (a
# clp_mcp_ personal token from the player's Settings, Connected agents; read-only by design) and Orrery.
PRODUCT_SERVERS = [("closelistening", "https://mcp.closelistening.app/mcp", "CLOSELISTENING_MCP_TOKEN", "Close Listening",
                    "the podcast corpus: search, episodes, people, topics, who said what"),
                   ("orrery", "https://mcp.orrerylearn.com/mcp", "ORRERY_MCP_TOKEN", "Orrery",
                    "orbital mechanics and sky calculations: transfers, launch windows, moon phase, visibility")]


def functions_of(spec):
    """Function definitions (name, description, JSON-schema parameters) from an OpenAPI spec."""
    out = []
    for path, ops in spec["paths"].items():
        for method, op in ops.items():
            props = {p["name"]: {**p.get("schema", {}), "description": p.get("description", "")} for p in op.get("parameters", [])}
            req = [p["name"] for p in op.get("parameters", []) if p.get("required")]
            # summary AND description: the description carries the usage rules (e.g. "no time filter")
            desc = " ".join(x for x in (op.get("summary"), op.get("description")) if x)
            out.append({"type": "function", "function": {"name": op["operationId"], "description": desc,
                        "parameters": {"type": "object", "properties": props, **({"required": req} if req else {})}}})
    return out


# the actions each agent gets: (domain, spec text, spec, auth metadata)
ACTIONS = [
    ("hub.tail6d0ed4.ts.net", SPEC_TEXT, SPEC, {"auth": {"type": "none"}}),
    (GT, GT_SPEC_TEXT, GT_SPEC, {"auth": {"type": "service_http", "authorization_type": "bearer"}, "api_key": GT_TOKEN}),
]
HUB = "hub.tail6d0ed4.ts.net"
SEARXNG = "searxng.tail6d0ed4.ts.net"   # infra/searxng, behind the mini's reverse proxy
# The translation service (chipi/translation-service, RFC-0018): MCP, no login (tailnet-only, as searxng).
TRANSLATE = "translate.tail6d0ed4.ts.net"
TRANSLATE_ADDR = "100.109.165.69"   # its tailnet address: LibreChat's SSRF guard checks the resolved IP
HUB_ADDR = "100.120.76.68"          # the hub's tailnet address: LibreChat's SSRF guard checks the resolved IP
MARK = "\n# The same system prompt as Open WebUI's"
LIBRECHAT, OPENWEBUI = "http://127.0.0.1:3080", "http://127.0.0.1:3081"
AGENT_NAME = "Homelab assistant"
ACC = dict(line.strip().split("=", 1) for line in open(os.path.expanduser("~/assistant-ui-eval-accounts.env")) if "=" in line)


# LibreChat refuses API calls without a browser User-Agent ("Illegal request") and logs each as a
# violation (no ban here: BAN_VIOLATIONS is unset), so this admin script presents one.
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0 Safari/537.36 apply-ui-config"


def call(base, method, path, token=None, body=None):
    req = urllib.request.Request(base + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Content-Type": "application/json", "User-Agent": UA,
                                          **({"Authorization": "Bearer " + token} if token else {})})
    with urllib.request.urlopen(req, timeout=60) as r:
        raw = r.read()
        return json.loads(raw) if raw else {}


def wait_up(url):
    for _ in range(40):
        try:
            if urllib.request.urlopen(url, timeout=5).status == 200:
                return
        except OSError:
            pass
        time.sleep(3)
    raise SystemExit(f"{url} did not come back within 2 minutes")


# ---------- LibreChat ----------

def librechat_yaml(agent_id):
    """Rewrite the generated block at the end of librechat.yaml; True when it changed."""
    spec = (f"      preset:\n        endpoint: \"agents\"\n        agent_id: \"{agent_id}\"\n" if agent_id else
            "      preset:\n        endpoint: \"Homelab gateway\"\n        model: \"assistant\"\n        modelLabel: \"Homelab\"\n"
            "        promptPrefix: |\n" + "\n".join("          " + l for l in PROMPT.replace("{{DATE}}", "{{current_datetime}}").splitlines()) + "\n")
    block = f"""{MARK} (system-prompt.txt) and tools; generated by apply-ui-config.py,
# do not edit by hand. Actions may call the hub and GlitchTip only. The default spec opens on the "{AGENT_NAME}" agent
# (prompt, model `assistant`, Grafana tools, hub status action), not on "My Agents".
actions:
  allowedDomains: ["{HUB}", "{GT}"]
  allowedAddresses: ["{HUB}:443", "{HUB_ADDR}:443", "{GT}:443", "{GT_ADDR}:443"]

modelSpecs:
  prioritize: true
  list:
    - name: homelab-assistant
      label: "{AGENT_NAME}"
      description: "assistant on the X3 (OpenRouter as failover), Grafana tools, hub status"
      default: true
      mcpServers: ["grafana", "translation"]
{spec}"""
    path = os.path.join(HERE, "librechat.yaml")
    s = open(path).read()
    i = s.find(MARK)
    new = (s[:i] if i >= 0 else s).rstrip("\n") + "\n" + block
    if new == s:
        return False
    open(path, "w").write(new)
    return True


def restart_librechat():
    subprocess.run(["docker", "restart", "assistant-eval-librechat"], check=True, stdout=subprocess.DEVNULL)
    wait_up(LIBRECHAT + "/api/config")


def librechat():
    def token():
        return call(LIBRECHAT, "POST", "/api/auth/login", body={"email": ACC["ASSISTANT_EVAL_USER"], "password": ACC["ASSISTANT_EVAL_PASSWORD"]})["token"]
    tok = token()
    agents = call(LIBRECHAT, "GET", "/api/agents?limit=100", tok).get("data", [])
    agent = next((a for a in agents if a.get("name") == AGENT_NAME), None)
    # the actions allowlist must be live before the action is added; keep the current spec target
    if librechat_yaml(agent["id"] if agent else None):
        restart_librechat()
        tok = token()
    body = {"name": AGENT_NAME, "description": "The homelab assistant: Grafana tools, the hub's status, GlitchTip errors",
            "instructions": PROMPT.replace("{{DATE}}", "{{current_datetime}}"),
            "provider": "Homelab gateway", "model": "assistant",
            "tools": ["sys__all__sys_mcp_grafana", "sys__all__sys_mcp_translation"]}
    if agent:
        keep = [t for t in agent.get("tools") or [] if "_action_" in t]   # the action's own tool entry
        body["tools"] = body["tools"] + keep
        agent = call(LIBRECHAT, "PATCH", f"/api/agents/{agent['id']}", tok, body)
    else:
        agent = call(LIBRECHAT, "POST", "/api/agents", tok, body)
    have = call(LIBRECHAT, "GET", "/api/agents/actions", tok) or []
    for domain, text, spec, meta in ACTIONS:
        existing = [a for a in have if a.get("agent_id") == agent["id"] and (a.get("metadata") or {}).get("domain") == domain]
        act = {"functions": functions_of(spec), "metadata": {"domain": domain, "raw_spec": text, **meta}}
        if existing:
            act["action_id"] = existing[0]["action_id"]
        call(LIBRECHAT, "POST", f"/api/agents/actions/{agent['id']}", tok, act)
    if librechat_yaml(agent["id"]):
        restart_librechat()
        tok = token()
    # the container must see the file as it is on disk: an editor or `sed -i` replaces the file, and the
    # single-file bind mount keeps the old one until a restart
    seen = subprocess.run(["docker", "exec", "assistant-eval-librechat", "cat", "/app/librechat.yaml"], capture_output=True, text=True).stdout
    if seen != open(os.path.join(HERE, "librechat.yaml")).read():
        restart_librechat()
        tok = token()
        print("LibreChat: restarted (the container saw an older librechat.yaml)")
    got = call(LIBRECHAT, "GET", f"/api/agents/{agent['id']}", tok)
    print(f"LibreChat: agent {got['id']} ({got.get('model')} on {got.get('provider')}), tools {got.get('tools')}, "
          f"instructions match system-prompt.txt: {got.get('instructions') == body['instructions']}; default spec opens on it")


# ---------- Open WebUI ----------

GATEWAY = "https://litellm.tail6d0ed4.ts.net/v1"   # the TLS name; the mini's plain :4001 drops connections


def openwebui():
    tok = call(OPENWEBUI, "POST", "/api/v1/auths/signin", body={"email": ACC["ASSISTANT_EVAL_USER"], "password": ACC["ASSISTANT_EVAL_PASSWORD"]})["token"]
    # the connection URL lives in Open WebUI's database (the env only seeds a fresh install); keys unchanged
    oc = call(OPENWEBUI, "GET", "/openai/config", tok)
    if oc.get("OPENAI_API_BASE_URLS") != [GATEWAY]:
        call(OPENWEBUI, "POST", "/openai/config/update", tok, {"ENABLE_OPENAI_API": True, "OPENAI_API_BASE_URLS": [GATEWAY],
             "OPENAI_API_KEYS": oc.get("OPENAI_API_KEYS") or [], "OPENAI_API_CONFIGS": oc.get("OPENAI_API_CONFIGS") or {}})
    print(f"Open WebUI: gateway {call(OPENWEBUI, 'GET', '/openai/config', tok).get('OPENAI_API_BASE_URLS')}")
    servers = [
        {"url": "http://mcp-grafana:8000/mcp", "path": "", "type": "mcp", "auth_type": "none", "key": "",
         "config": {"enable": True},
         "info": {"id": "grafana", "name": "Grafana", "description": "Grafana, read-only: alerts, alert rules, dashboards, VictoriaMetrics (Prometheus) queries"}},
        {"url": f"https://{HUB}", "path": "openapi.json", "type": "openapi", "auth_type": "none", "key": "",
         "config": {"enable": True},
         "info": {"id": "hubstatus", "name": "Homelab status", "description": SPEC["info"]["description"]}},
        {"url": f"https://{GT}", "path": f"https://{HUB}/glitchtip-openapi.json", "type": "openapi", "auth_type": "bearer",
         "key": GT_TOKEN, "config": {"enable": True},
         "info": {"id": "glitchtip", "name": "Homelab errors (GlitchTip)", "description": GT_SPEC["info"]["description"]}},
        {"url": f"https://{TRANSLATE}/mcp", "path": "", "type": "mcp", "auth_type": "none", "key": "",
         "config": {"enable": True},
         "info": {"id": "translation", "name": "Translation", "description": "translate whole documents (Markdown or "
                  "text) between languages on the homelab's TranslateGemma: pass the whole text in one call"}},
    ] + [
        {"url": f"https://{SB}{path}", "path": "", "type": "mcp", "auth_type": "bearer", "key": ENV[var],
         "config": {"enable": True}, "info": {"id": sid, "name": name, "description": desc}}
        for sid, path, var, name, desc in SB_SERVERS
    ] + [
        {"url": url, "path": "", "type": "mcp", "auth_type": "bearer", "key": ENV[var],
         "config": {"enable": True}, "info": {"id": sid, "name": name, "description": desc}}
        for sid, url, var, name, desc in PRODUCT_SERVERS if ENV.get(var)
    ]
    call(OPENWEBUI, "POST", "/api/v1/configs/tool_servers", tok, {"TOOL_SERVER_CONNECTIONS": servers})
    # Web search through the homelab's SearXNG (infra/searxng; the chat route's C4). Three results, whose
    # pages Open WebUI fetches, splits and ranks itself, so only the relevant parts reach the model: the
    # chat route keeps context small. The operator switches it on per chat (the Web Search toggle).
    rc = call(OPENWEBUI, "GET", "/api/v1/retrieval/config", tok)
    web = dict(rc.get("web") or {}, ENABLE_WEB_SEARCH=True, WEB_SEARCH_ENGINE="searxng",
               SEARXNG_QUERY_URL=f"https://{SEARXNG}/search?q=<query>", WEB_SEARCH_RESULT_COUNT=3)
    call(OPENWEBUI, "POST", "/api/v1/retrieval/config/update", tok, {"web": web})
    got_web = call(OPENWEBUI, "GET", "/api/v1/retrieval/config", tok).get("web") or {}
    print(f"Open WebUI: web search {got_web.get('ENABLE_WEB_SEARCH')} via {got_web.get('WEB_SEARCH_ENGINE')} "
          f"{got_web.get('SEARXNG_QUERY_URL')}")
    # Memory: facts about the operator carried across chats (Settings, Personalization, Memory lists and
    # edits them). The background review lets the model extract them every 10 turns, on the same local
    # route; without it memories are added only by hand.
    call(OPENWEBUI, "POST", "/api/v1/configs/import", tok, {"config": {"memories.background_review.enable": True}})
    mem = call(OPENWEBUI, "GET", "/api/v1/configs/namespace/memories", tok)
    print(f"Open WebUI: memories {mem.get('memories.enable')}, background review {mem.get('memories.background_review.enable')}")
    # The image reader (image_reader.py): a filter that hands each image to LiteLLM's `vision` alias and
    # gives the text model the reading instead (the team pattern, C5). Its key is this stack's own
    # LiteLLM key (models assistant and vision).
    fn = {"id": "image_reader", "name": "Image reader", "content": open(os.path.join(HERE, "image_reader.py")).read(),
          "meta": {"description": "images read by the vision model; the text model answers"}}
    try:
        call(OPENWEBUI, "POST", "/api/v1/functions/id/image_reader/update", tok, fn)
    except urllib.error.HTTPError:
        call(OPENWEBUI, "POST", "/api/v1/functions/create", tok, fn)
    if not call(OPENWEBUI, "GET", "/api/v1/functions/id/image_reader", tok).get("is_active"):
        call(OPENWEBUI, "POST", "/api/v1/functions/id/image_reader/toggle", tok)
    call(OPENWEBUI, "POST", "/api/v1/functions/id/image_reader/valves/update", tok,
         {"base_url": GATEWAY, "api_key": ENV["LITELLM_API_KEY"], "model": "vision", "timeout": 90})
    print(f"Open WebUI: image reader active {call(OPENWEBUI, 'GET', '/api/v1/functions/id/image_reader', tok).get('is_active')}")
    # Open WebUI offers its search_web and fetch_url tools only to a model with the web_search
    # capability; the model then decides when to search (native tool calling).
    caps = {"file_upload": True, "web_search": True, "citations": True, "usage": True, "memory": True}
    model = {"id": "assistant", "base_model_id": None, "name": "assistant",
             "meta": {"description": "assistant on the X3 (OpenRouter as failover), Grafana tools, hub status",
                      "toolIds": ["server:mcp:grafana", "server:hubstatus", "server:glitchtip", "server:mcp:translation"],
                      "capabilities": caps},
             "params": {"system": PROMPT.replace("{{DATE}}", "{{CURRENT_DATETIME}}")}}
    # "Chat": the everyday ChatGPT-style model (docs/reference/x3-chat-model.md C1-C4), the same `assistant`
    # route, with web search on by default, the second brain's tools, and no homelab tools.
    chat = {"id": "chat", "base_model_id": "assistant", "name": "Chat",
            "meta": {"description": "everyday chat on the homelab's own model, with web search and the second brain",
                     "toolIds": ["server:mcp:translation"] + [f"server:mcp:{sid}" for sid, *_ in SB_SERVERS]
                                + [f"server:mcp:{sid}" for sid, _, var, *_ in PRODUCT_SERVERS if ENV.get(var)],
                     "filterIds": ["image_reader"],
                     # vision: the page accepts images; the image reader turns them into text first
                     "capabilities": {**caps, "vision": True}, "defaultFeatureIds": ["web_search", "memory"]},
            # legacy: with the Web Search toggle on, Open WebUI searches before every answer. Under native
            # tool calling the model decides, and Qwen3-30B answered from memory with an invented link
            # instead of searching (2026-12-04).
            "params": {"system": CHAT_PROMPT, "function_calling": "legacy"}}
    # "Chat (Alibaba auto)": Chat on the Alibaba token plan's `auto` router (the plan picks the model; LiteLLM's
    # `ali-auto`, $0 a call on the subscription), everything else as Chat, to compare the two (operator 2026-12-04).
    # The prompt's identity line names Qwen3-30B on the homelab's hardware; this one says what it is instead.
    ident = next(l for l in CHAT_PROMPT.splitlines() if l.startswith("You are Qwen3-30B"))
    chat_ali = dict(chat, id="chat-ali-auto", base_model_id="ali-auto", name="Chat (Alibaba auto)",
                    meta=dict(chat["meta"], description="Chat on the Alibaba token plan's auto router, through the homelab LiteLLM"),
                    params=dict(chat["params"], system=CHAT_PROMPT.replace(ident, (
                        "You run on Alibaba's hosted models (its auto router picks one per request), reached through the "
                        "homelab's gateway, not on the operator's own hardware. If asked what you are, say exactly that."))))
    # "Translate": a picker entry for whole documents. Chat's legacy tool calling hands the tool's result to the model
    # as context and the model rewrote it (2026-12-11: the service's "Packen Sie" came back as "Bringen Sie"); native
    # tool calling on `assistant` returned the service's translation verbatim. Only the translation tool, and a prompt
    # that passes its output through.
    translate = {"id": "translate", "base_model_id": "assistant", "name": "Translate",
                 "meta": {"description": "whole documents through the homelab's translation service (TranslateGemma): "
                                         "paste the text and name the target language",
                          "toolIds": ["server:mcp:translation"], "capabilities": {"citations": False, "usage": True}},
                 "params": {"function_calling": "native", "system": (
                     "You are a translation desk. For every request, call the `translate` tool once with the user's "
                     "whole text, exactly as given, and the target language they ask for (ISO 639-1 code; English if "
                     "they name none); leave `source` out, the tool detects it. If the tool answers status `running`, "
                     "call `translation_result` with its `job_id` until the status is `done`. Reply with the tool's "
                     "`translation` exactly as returned: do not change, shorten, summarise or comment on it. If the "
                     "report lists failed sentences, add one line after the translation saying how many. Never "
                     "translate by yourself; if the tool fails, say so.")}}
    for m in (model, chat, chat_ali, translate):
        try:
            call(OPENWEBUI, "POST", f"/api/v1/models/model/update?id={m['id']}", tok, m)
        except urllib.error.HTTPError:
            call(OPENWEBUI, "POST", "/api/v1/models/create", tok, m)
    got = call(OPENWEBUI, "GET", "/api/v1/models/model?id=assistant", tok)
    if (got.get("params") or {}).get("system") != model["params"]["system"]:
        raise SystemExit("Open WebUI: the stored system prompt differs from system-prompt.txt")
    print(f"Open WebUI: system prompt matches system-prompt.txt; tools {(got.get('meta') or {}).get('toolIds')}; "
          f"tool servers {[s['info']['id'] for s in servers]}")


if __name__ == "__main__":
    librechat()
    openwebui()
