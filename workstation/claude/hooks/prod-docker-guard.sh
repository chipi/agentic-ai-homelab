#!/usr/bin/env bash
# prod-docker-guard.sh — Claude Code PreToolUse hook (Bash|ctx_shell matcher). Backlog item B5, operator
# 2026-11-29: refuse agent docker commands that reach the Mac mini's production engine. A deny on one
# path, never a prompt. Rule: ~/.config/AGENTS.md section 3, docs/recipes/dev-docker-engine.md.
#
# Only on the mini (Darwin with the `devengine` command installed, /usr/local/bin/devengine). Everywhere else
# (the X3, the laptop) it exits 0 at once. PROD_DOCKER_GUARD_HOST=mini|other forces the answer (tests only).
#
# Decision (what is denied, what is allowed):
#   DENIED  1. a docker / docker compose / docker-compose command that names no engine at all (the CLI then
#              uses the current context, `default`, which is production): reads too (ps, logs, inspect),
#              since a read from a dev session still lands on production. An engine is named by
#              --context/-c, -H/--host after docker (or after `compose` for docker-compose), or a
#              DOCKER_CONTEXT= / DOCKER_HOST= prefix on the same command, or an earlier `export` of either.
#           2. any mention of the production socket, /var/run/docker.sock, in a command that runs something
#              (-v /var/run/docker.sock, curl --unix-socket /var/run/docker.sock, DOCKER_HOST=unix://...).
#              Not in a command whose program only reads or prints text (grep, cat, echo, git, ...).
#   ALLOWED Any named engine, including `--context default`: that is the explicit, deliberate production
#           form the recipe asks for, and the one an ops session uses (deploy scripts pin their own engine
#           and are not looked into). The socket path itself is refused because the recipe's contract is
#           "never the production socket" and `--context default` says the same thing without it.
#           Subcommands that never contact an engine: context, help, login, logout, completion, manifest,
#           `--version`, a bare `docker`, compose config/version/help/convert.
#
# Parsing: the command is cut at ; & | ( ) and newlines after dropping heredoc bodies, comments and quoted
# strings with whitespace (the same scan as command-ask-guard.sh, so a commit message that says "docker run"
# is not a docker command). A segment is a docker command when its command word is docker, after env
# assignments, sudo, env, command, exec, time, nohup, timeout, xargs, `!` and shell keywords (if/then/do/
# while...). Text a shell runs again (bash -c "...", eval, su, lean-ctx -c the unwrapping did not match) is
# checked with its quotes as spaces.
# Known limits: a command assembled at runtime (`D="docker --context dev"; $D ps`, `$(echo docker) ps`) is not
# seen, in either direction; a script file that runs docker is not read; `docker context use dev` in an
# earlier command does not count (the recipe says the same); a DOCKER_CONTEXT=dev assignment on its own
# statement without `export` does not reach docker and is treated as unnamed; `ssh host docker ps` runs on
# another host and is allowed; an option that takes a value we do not know (e.g. a new global flag) may be
# read as the subcommand.
#
# PreToolUse contract: {tool_name, tool_input} as JSON on stdin; a deny is `permissionDecision: "deny"` with
# a reason that names the fix, exit 0. Every other path allows (no output, exit 0), including
# PROD_DOCKER_GUARD=off (the operator's escape hatch; agents never set it) and no jq / an unreadable
# payload: fail-open, a broken guard must never block every command. Bash 3.2 (the mini) and Linux.

set -uo pipefail

allow() { exit 0; }
deny() {
    jq -n --arg r "$1" \
      '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}' \
      2>/dev/null || allow
    exit 0
}

[ "${PROD_DOCKER_GUARD:-on}" = "off" ] && allow
case "${PROD_DOCKER_GUARD_HOST:-}" in
    mini) ;;
    other) allow ;;
    *) [ "$(uname -s 2>/dev/null)" = Darwin ] && { command -v devengine >/dev/null 2>&1 || [ -x /usr/local/bin/devengine ]; } || allow ;;
esac
command -v jq >/dev/null 2>&1 || allow
payload="$(cat 2>/dev/null)" || allow
tool="$(jq -r '.tool_name // empty' <<<"$payload" 2>/dev/null)" || allow
case "$tool" in Bash|bash|mcp__lean-ctx__ctx_shell|mcp__lean-ctx__shell|mcp__lean-ctx__ctx_execute) ;; *) allow ;; esac
cmd="$(jq -r '.tool_input.command // .tool_input.code // empty' <<<"$payload" 2>/dev/null)" || allow
[ -n "$cmd" ] || allow
case "$cmd" in *docker*) ;; *) allow ;; esac

# lean-ctx's rewrite, `lean-ctx -c '<command>'[ && pwd -P >| file]`, runs <command>: check that.
if [[ "$cmd" =~ ^[[:space:]]*(\{[[:space:]]*)?([^[:space:]]*/)?lean-ctx[[:space:]]+-c[[:space:]]+\' ]]; then
    rest="${cmd:${#BASH_REMATCH[0]}}"
    tail_re="'([[:space:]]*\\}[[:space:]]*(&&[[:space:]]*pwd -P >\\|[[:space:]]*[^;&|[:space:]]+)?)?[[:space:]]*\$"
    if [[ "$rest" =~ $tail_re ]]; then
        cmd="${rest:0:$(( ${#rest} - ${#BASH_REMATCH[0]} ))}"
    fi
fi

S='(^|[;&|(`[:space:]])'

# What the shell will run: drop heredoc bodies, comments and quoted strings containing whitespace.
code="$(printf '%s\n' "$cmd" | awk '
function flushq() { if (buf ~ /[ \t\n]/) out = out " "; else out = out " " buf " "; buf = "" }
{
    line = $0
    if (hd != "") { t = line; if (hdtab) sub(/^\t+/, "", t); if (t == hd) hd = ""; out = out "\n"; next }
    n = length(line); i = 1; pend = ""
    while (i <= n) {
        c = substr(line, i, 1)
        if (q == "s") { if (c == "\047") { q = ""; flushq() } else buf = buf c; i++; continue }
        if (q == "d") {
            if (c == "\\" && i < n) { buf = buf c substr(line, i + 1, 1); i += 2; continue }
            if (c == "\"") { q = ""; flushq() } else buf = buf c
            i++; continue
        }
        if (c == "\\" && i < n) { out = out c substr(line, i + 1, 1); i += 2; continue }
        if (c == "\047") { q = "s"; i++; continue }
        if (c == "\"") { q = "d"; i++; continue }
        if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;&|(]/)) break
        if (substr(line, i, 2) == "<<" && substr(line, i, 3) != "<<<") {
            rest = substr(line, i + 2); tab = 0
            if (substr(rest, 1, 1) == "-") { tab = 1; rest = substr(rest, 2) }
            sub(/^[ \t]*/, "", rest)
            if (match(rest, /^[\047"]?[A-Za-z0-9_]+/)) { pend = substr(rest, RSTART, RLENGTH); gsub(/[\047"]/, "", pend); ptab = tab }
            out = out "<<"; i += 2; continue
        }
        out = out c; i++
    }
    if (q != "") buf = buf "\n"; else out = out "\n"
    if (pend != "") { hd = pend; hdtab = ptab }
}
END { if (q != "") flushq(); printf "%s", out }')" || code="$cmd"

SH='(bash|sh|zsh|dash|ksh)'
reruns() {
    printf '%s' "$code" | grep -Eq -- "${S}(eval|su)([[:space:]]|\$)" && return 0
    printf '%s' "$code" | grep -Eq -- "${S}([^[:space:]]*/)?lean-ctx[[:space:]]+-c([[:space:]]|\$)" && return 0
    printf '%s' "$code" | grep -Eq -- "${S}${SH}[[:space:]]+-[A-Za-z]*[cs]" && return 0
    printf '%s' "$code" | grep -Eq -- "${S}${SH}[[:space:]]*(<|\$|[;&|)])" && return 0
    return 1
}
text="$code"
if reruns; then
    text="$(printf '%s' "$cmd" | tr "\"'" '  ')"
fi

segments() { printf '%s\n' "$text" | tr ';&|()`' '\n\n\n\n\n\n'; }

# Rule 2: the production socket by name, in a command that does more than read or print text.
SOCK_RE='(/private)?/var/run/docker\.sock'
TEXT_TOOLS=" grep egrep fgrep rg ag cat head tail less more wc ls stat echo printf git sed awk diff test [ "
while IFS= read -r seg; do
    printf '%s' "$seg" | grep -Eq -- "$SOCK_RE" || continue
    set -f; set -- $seg; set +f
    while [ $# -gt 0 ]; do case "$1" in [A-Za-z_]*=*) shift ;; *) break ;; esac; done
    prog="${1:-}"; prog="${prog##*/}"
    case "$TEXT_TOOLS" in *" $prog "*) continue ;; esac
    deny "prod-docker-guard: this command names /var/run/docker.sock, the mini's production Docker engine, which is closed to development (~/.config/AGENTS.md section 3, docs/recipes/dev-docker-engine.md). Use the dev engine: \`devengine start\`, then \`docker --context dev ...\`. If production is deliberate, say so with \`docker --context default ...\` instead of the socket path."
done < <(segments)

# Rule 1: a docker command that names no engine.
find_docker() {   # $1 = a segment; 0 when its command word is docker, with DRest, DBin and DPin set
    local w
    DRest=""; DBin=docker; DPin=0
    set -f; set -- $1; set +f
    while [ $# -gt 0 ]; do
        w="$1"; shift
        case "$w" in
            DOCKER_CONTEXT=*|DOCKER_HOST=*) DPin=1 ;;
            [A-Za-z_]*=*) ;;
            sudo)
                while [ $# -gt 0 ]; do
                    case "$1" in
                        -u|-g|-h|-p|-C|-D|-R|-T|-U) shift; [ $# -gt 0 ] && shift ;;
                        -*) shift ;;
                        *) break ;;
                    esac
                done ;;
            env)
                while [ $# -gt 0 ]; do
                    case "$1" in
                        -u|-C|-S) shift; [ $# -gt 0 ] && shift ;;
                        -*) shift ;;
                        *) break ;;
                    esac
                done ;;
            xargs)
                while [ $# -gt 0 ]; do
                    case "$1" in
                        -I|-n|-P|-L|-s|-d|-E) shift; [ $# -gt 0 ] && shift ;;
                        -*) shift ;;
                        *) break ;;
                    esac
                done ;;
            timeout)
                while [ $# -gt 0 ]; do
                    case "$1" in -s|-k) shift; [ $# -gt 0 ] && shift ;; -*) shift ;; *) break ;; esac
                done
                [ $# -gt 0 ] && shift ;;
            bash|sh|zsh|dash|ksh|lean-ctx|*/bash|*/sh|*/zsh|*/lean-ctx)   # bash -c "docker ..." (quotes are spaces here)
                while [ $# -gt 0 ]; do case "$1" in -*) shift ;; *) break ;; esac; done ;;
            eval|command|exec|time|nohup|builtin|'!'|if|then|else|elif|do|while|until|'{'|'}') ;;
            docker|*/docker) DRest="$*"; return 0 ;;
            docker-compose|*/docker-compose) DRest="$*"; DBin=compose; return 0 ;;
            *) return 1 ;;
        esac
    done
    return 1
}

unnamed() {   # 0 = the docker command in DRest names no engine and contacts one
    local w sub="" act="" pinned="$DPin"
    set -f; set -- $DRest; set +f
    [ "$DBin" = compose ] && sub=compose
    while [ $# -gt 0 ] && [ -z "$sub" ]; do
        w="$1"; shift
        case "$w" in
            --context|-c|-H|--host) pinned=1; [ $# -gt 0 ] && shift ;;
            --context=*|--host=*|-H?*) pinned=1 ;;
            --config|--log-level|-l|--tlscacert|--tlscert|--tlskey) [ $# -gt 0 ] && shift ;;
            -*) ;;
            *) sub="$w" ;;
        esac
    done
    if [ "$sub" = compose ]; then
        while [ $# -gt 0 ] && [ -z "$act" ]; do
            w="$1"; shift
            case "$w" in
                --context|-c|-H|--host) pinned=1; [ $# -gt 0 ] && shift ;;
                --context=*|--host=*|-H?*) pinned=1 ;;
                -f|--file|-p|--project-name|--profile|--env-file|--project-directory|--ansi|--parallel|--progress) [ $# -gt 0 ] && shift ;;
                -*) ;;
                *) act="$w" ;;
            esac
        done
    fi
    [ "$pinned" = 1 ] && return 1
    case "$sub" in
        ''|context|help|login|logout|completion|manifest) return 1 ;;
        compose) case "$act" in ''|config|version|help|convert) return 1 ;; esac ;;
    esac
    return 0
}

# an earlier `export DOCKER_CONTEXT=...` / `export DOCKER_HOST=...` names the engine for the rest
printf '%s' "$text" | grep -Eq -- "${S}export[[:space:]]+DOCKER_(CONTEXT|HOST)=" && allow

while IFS= read -r seg; do
    find_docker "$seg" || continue
    unnamed || continue
    deny "prod-docker-guard: this docker command names no engine, so it runs on the mini's production Docker engine (~/.config/AGENTS.md section 3, docs/recipes/dev-docker-engine.md). For development: \`devengine start\`, then add \`--context dev\` (or DOCKER_CONTEXT=dev on the command). For a deliberate production command add \`--context default\`."
done < <(segments)
allow
