#!/usr/bin/env python3
"""email-egress-guard.py — Claude Code PreToolUse hook. Blocks any tool call that would send the
operator's personal email address over the network (operator, 2026-11-26: an agent put it in a
User-Agent header to Wikimedia from several scripts, after being told not to).

What counts as sending it:
- a shell command that contains a protected address and a network call (curl, wget, fetch(,
  urllib, requests., http://, gh api, a User-Agent header, ...);
- a shell command that runs a script file (.mjs .js .cjs .ts .py .sh ...) whose text contains a
  protected address and a network call;
- a Write or Edit that puts a protected address into a file that also makes a network call;
- WebFetch / WebSearch with a protected address anywhere in the input.

Protected addresses: one per line in ~/.config/egress-guard/protected.txt, plus `git config
--global user.email`. The addresses are kept out of this file so the hook can be edited freely.

PreToolUse contract: JSON on stdin; a block prints a deny decision and exits 0. Every other path
allows with no output. Internal errors allow (fail-open), as the other guards here do; the test
file (email-egress-guard.test.sh) is what keeps the blocking paths honest.
"""
import json
import os
import re
import shlex
import subprocess
import sys

NET = re.compile(
    r"https?://|\bcurl\b|\bwget\b|\bfetch\s*\(|urllib|\brequests\.|http\.client|\baxios\b|"
    r"XMLHttpRequest|\bgh\s+api\b|user-agent|\bnc\s|\bssh\b|\bscp\b|playwright|page\.goto",
    re.IGNORECASE,
)
SCRIPT_EXT = (".mjs", ".js", ".cjs", ".ts", ".py", ".sh", ".bash", ".rb", ".pl")
SHELL_TOOLS = {"Bash", "bash", "mcp__lean-ctx__ctx_shell", "mcp__lean-ctx__shell", "mcp__lean-ctx__ctx_execute"}


def protected() -> list[str]:
    out: set[str] = set()
    path = os.path.expanduser("~/.config/egress-guard/protected.txt")
    try:
        with open(path, encoding="utf-8") as f:
            out.update(line.strip().lower() for line in f if line.strip() and not line.startswith("#"))
    except OSError:
        pass
    try:
        g = subprocess.run(["git", "config", "--global", "user.email"], capture_output=True, text=True, timeout=3)
        if g.stdout.strip():
            out.add(g.stdout.strip().lower())
    except Exception:
        pass
    return sorted(out)


def has_addr(text: str, addrs: list[str]) -> bool:
    low = text.lower()
    return any(a in low for a in addrs)


def deny(reason: str) -> None:
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}))
    sys.exit(0)


def read(path: str) -> str:
    try:
        if os.path.getsize(path) > 4_000_000:
            return ""
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def script_files(cmd: str, cwd: str) -> list[str]:
    try:
        words = shlex.split(cmd, posix=True)
    except ValueError:
        words = cmd.split()
    found = []
    for w in words:
        w = w.strip(";&|()")
        if not w.endswith(SCRIPT_EXT):
            continue
        p = os.path.expanduser(w)
        if not os.path.isabs(p):
            p = os.path.join(cwd or os.getcwd(), p)
        if os.path.isfile(p):
            found.append(p)
    return found


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return
    tool = payload.get("tool_name", "")
    inp = payload.get("tool_input") or {}
    cwd = payload.get("cwd") or ""
    addrs = protected()
    if not addrs:
        return
    msg = "email-egress-guard: the operator's personal email address must never be sent over the network (headers, URLs, payloads). Use a generic User-Agent with no contact details."

    if tool in SHELL_TOOLS:
        cmd = str(inp.get("command") or inp.get("cmd") or "")
        if has_addr(cmd, addrs) and NET.search(cmd):
            deny(msg)
        for p in script_files(cmd, cwd):
            text = read(p)
            if has_addr(text, addrs) and NET.search(text):
                deny(f"{msg} The script {p} contains it next to a network call.")
    elif tool == "Write":
        text = str(inp.get("content") or "")
        if has_addr(text, addrs) and NET.search(text):
            deny(msg)
    elif tool == "Edit":
        new = str(inp.get("new_string") or "")
        if has_addr(new, addrs):
            whole = read(str(inp.get("file_path") or "")) + "\n" + new
            if NET.search(whole):
                deny(msg)
    elif tool in ("WebFetch", "WebSearch"):
        if has_addr(json.dumps(inp), addrs):
            deny(msg)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        pass
