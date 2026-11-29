#!/usr/bin/env bash
# Tests for prod-docker-guard.sh: each case feeds a PreToolUse payload and checks deny vs allow.
# Run: bash workstation/claude/hooks/prod-docker-guard.test.sh   (exit 1 on any failure)
# Bash 3.2 safe (no associative arrays, mapfile or ${var,,}).
set -uo pipefail
H="$(cd "$(dirname "$0")" && pwd)/prod-docker-guard.sh"
command -v jq >/dev/null || { echo "jq required for tests"; exit 2; }
pass=0; fail=0
t() {   # $1 expected (deny|allow), $2 tool, $3 command, [$4 host: mini (default) | other]
    local out got
    out="$(jq -n --arg t "$2" --arg c "$3" '{tool_name:$t, tool_input:{command:$c}}' | PROD_DOCKER_GUARD_HOST="${4:-mini}" bash "$H")"
    got=allow; printf '%s' "$out" | grep -q '"permissionDecision": *"deny"' && got=deny
    if [ "$got" = "$1" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL want $1 got $got: [$2] $3"; fi
}

# no engine named: production, reads included
t deny  Bash                      "docker ps"
t deny  Bash                      "docker ps -a --format '{{.Names}}'"
t deny  Bash                      "docker logs -f n8n"
t deny  Bash                      "docker inspect n8n"
t deny  Bash                      "docker info"
t deny  Bash                      "docker run --rm alpine true"
t deny  Bash                      "docker compose up -d"
t deny  Bash                      "docker compose -f a.yml -p x down"
t deny  Bash                      "docker-compose up -d"
t deny  Bash                      "docker-compose -f a.yml ps"
t deny  mcp__lean-ctx__ctx_shell  "docker ps"
t deny  Bash                      "docker -l debug ps"
t deny  Bash                      "docker --config /tmp/c ps"
t deny  Bash                      "cd /w && docker build -t x ."
t deny  Bash                      "docker --context dev ps; docker ps"
t deny  Bash                      "docker --context dev ps && docker ps"
t deny  Bash                      "docker ps | grep n8n"
t deny  Bash                      "echo start | cat; (docker ps)"
t deny  Bash                      'ids=$(docker ps -q)'
t deny  Bash                      'for c in a b; do docker restart $c; done'
t deny  Bash                      "if docker ps >/dev/null 2>&1; then echo up; fi"
t deny  Bash                      "sudo docker ps"
t deny  Bash                      "sudo -u claude docker ps"
t deny  Bash                      "sudo -E -n docker ps"
t deny  Bash                      "FOO=1 docker ps"
t deny  Bash                      "env FOO=1 docker ps"
t deny  Bash                      "timeout 60 docker ps"
t deny  Bash                      "nohup docker ps &"
t deny  Bash                      "echo x | xargs -n1 docker rm"
t deny  Bash                      "/usr/local/bin/docker ps"
t deny  Bash                      "DOCKER_CONTEXT=dev; docker ps"
t deny  Bash                      "docker context use dev && docker ps"
t deny  Bash                      "bash -c 'docker ps'"
t deny  Bash                      'sh -c "cd /w && docker compose up -d"'
t deny  Bash                      "lean-ctx -c 'docker ps'"
t deny  Bash                      "{ docker ps; } 2>&1"
t deny  Bash                      "docker compose --profile x up -d"

# the production socket by name, in any command that runs something
t deny  Bash                      "docker run -v /var/run/docker.sock:/var/run/docker.sock alpine true"
t deny  Bash                      "docker --context dev run -v /var/run/docker.sock:/var/run/docker.sock alpine true"
t deny  Bash                      "curl --unix-socket /var/run/docker.sock http://localhost/containers/json"
t deny  Bash                      "DOCKER_HOST=unix:///var/run/docker.sock docker ps"
t deny  Bash                      "docker -H unix:///var/run/docker.sock ps"
t deny  Bash                      "export DOCKER_HOST=unix:///var/run/docker.sock; docker ps"
t deny  Bash                      "socat - UNIX-CONNECT:/var/run/docker.sock"
t deny  Bash                      "ls /x && curl --unix-socket /private/var/run/docker.sock http://x/info"
t deny  mcp__lean-ctx__ctx_shell  "curl --unix-socket /var/run/docker.sock http://x/info"

# a named engine: dev, default (deliberate production), any context, any host
t allow Bash                      "docker --context dev ps"
t allow Bash                      "docker --context dev run --rm alpine true"
t allow Bash                      "docker -c dev run --rm alpine true"
t allow Bash                      "docker --context=dev ps"
t allow Bash                      "docker --context default ps"
t allow Bash                      "docker --context default compose -f a.yml up -d"
t allow Bash                      "DOCKER_CONTEXT=dev docker ps"
t allow Bash                      "DOCKER_CONTEXT=default docker ps"
t allow Bash                      "export DOCKER_CONTEXT=dev; docker run --rm alpine true"
t allow Bash                      "DOCKER_HOST=unix:///var/run/docker-dev.sock docker ps"
t allow Bash                      "DOCKER_HOST=unix:///var/_dockerhost/.colima/default/docker.sock docker ps"
t allow Bash                      "docker -H unix:///var/run/docker-dev.sock ps"
t allow Bash                      "docker --host=tcp://h:2375 ps"
t allow Bash                      "docker --context dev compose up -d"
t allow Bash                      "docker --context dev compose -f a.yml -p x up -d"
t allow Bash                      "docker compose --context dev up -d"
t allow Bash                      "docker-compose --context dev up -d"
t allow Bash                      "sudo docker --context dev ps"
t allow Bash                      "sudo -u claude env DOCKER_CONTEXT=dev docker ps"
t allow Bash                      "docker --context dev ps; docker --context dev logs x"
t allow Bash                      "docker --context dev ps | docker --context dev rm x"
t allow Bash                      "bash -c 'docker --context dev ps'"
t allow Bash                      "lean-ctx -c 'docker --context dev ps'"
t allow Bash                      "/usr/local/bin/devengine start && docker --context dev ps"
t allow Bash                      "devengine status"
t allow mcp__lean-ctx__ctx_shell  "docker --context dev ps"

# subcommands that never contact an engine
t allow Bash                      "docker context ls"
t allow Bash                      "docker context inspect dev --format '{{.Endpoints.docker.Host}}'"
t allow Bash                      "docker context show"
t allow Bash                      "docker --version"
t allow Bash                      "docker help run"
t allow Bash                      "docker login ghcr.io"
t allow Bash                      "docker compose config"
t allow Bash                      "docker compose -f a.yml config --quiet"
t allow Bash                      "docker compose version"
t allow Bash                      "docker manifest inspect alpine"

# the word docker or the socket path in text that is not run, or in a program that only reads text
t allow Bash                      "git commit -m 'fix docker run on the mini'"
t allow Bash                      'git commit -m "docker ps -a and /var/run/docker.sock in the docs"'
t allow Bash                      "echo docker ps"
t allow Bash                      "echo 'docker run x' > /tmp/note"
t allow Bash                      "grep -rn docker docs/"
t allow Bash                      "grep -rn /var/run/docker.sock docs/"
t allow Bash                      "cat /var/run/docker.sock.note"
t allow Bash                      "git log -S/var/run/docker.sock --oneline"
t allow Bash                      "rg -l /var/run/docker.sock infra"
t allow Bash                      "ls docker/ && cat docker-notes.txt"
t allow Bash                      "vim docker-compose.yml"
t allow Bash                      "sed -n 1,20p docker-compose.yml"
t allow Bash                      "ssh homelab 'docker ps'"
t allow Bash                      "ssh homelab docker ps"
t allow Bash                      "ssh -i k host \"docker exec n8n ls\""
t allow Bash                      "docker=1; echo \$docker"
t allow Bash                      'cat > /tmp/x.md <<EOF
run docker ps on the mini, socket /var/run/docker.sock
EOF'
t allow Bash                      "# docker ps"
t allow Bash                      "ls -la"
t allow Bash                      "git push origin main"
t allow Bash                      "dockerd --version"
t allow Bash                      "python3 docker_helper.py"

# other tools and malformed input
t allow Read                      "docker ps"
t allow Edit                      "docker ps"

# not the mini: the X3, the laptop
t allow Bash                      "docker ps"                                             other
t allow Bash                      "docker run -v /var/run/docker.sock:/var/run/docker.sock x" other
t allow mcp__lean-ctx__ctx_shell  "docker compose up -d"                                  other

# escape hatch, empty command, garbage payload
out="$(jq -n '{tool_name:"Bash",tool_input:{command:"docker ps"}}' | PROD_DOCKER_GUARD=off PROD_DOCKER_GUARD_HOST=mini bash "$H")"
if [ -z "$out" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL PROD_DOCKER_GUARD=off should allow"; fi
out="$(printf 'not json' | PROD_DOCKER_GUARD_HOST=mini bash "$H")"
if [ -z "$out" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL garbage payload should fail open"; fi
out="$(printf '' | PROD_DOCKER_GUARD_HOST=mini bash "$H")"
if [ -z "$out" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL empty payload should fail open"; fi
# without the override, a Linux host allows (the real host detection)
if [ "$(uname -s)" != Darwin ]; then
    out="$(jq -n '{tool_name:"Bash",tool_input:{command:"docker ps"}}' | bash "$H")"
    if [ -z "$out" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL non-Darwin host should allow"; fi
fi
# the deny names the fix
out="$(jq -n '{tool_name:"Bash",tool_input:{command:"docker ps"}}' | PROD_DOCKER_GUARD_HOST=mini bash "$H")"
if printf '%s' "$out" | grep -q -- '--context dev' && printf '%s' "$out" | grep -q -- '--context default'; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL deny reason should name --context dev and --context default"; fi

echo "prod-docker-guard: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
