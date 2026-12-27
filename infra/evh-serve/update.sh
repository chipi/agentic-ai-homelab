#!/usr/bin/env bash
# Keeps each eval project's catalog and MCP server current. On svc-1 since 2026-12-23 (ADR-0016), run by
# evh-serve.timer every 5 minutes (before that the mini's launchd com.homelab.evh-serve), and safe to run by hand at any time:
#   update.sh                     every instance in instances/
#   update.sh fleet-evals         one instance
#   update.sh fleet-evals --force rebuild the catalog at the same commit
# Per instance: sync the checkout volume to the branch; build the harness image when the pin is new;
# rebuild the catalog when the commit moved; make sure catalog and mcp run. One line per instance:
# OK, UP TO DATE or FAIL. Exit 1 when any instance failed.
set -uo pipefail
export PATH=/usr/local/bin:/opt/homebrew/bin:$PATH
HERE="$(cd "$(dirname "$0")" && pwd)"
KEYS="${EVH_SERVE_KEYS:-$HOME/.config/evh-serve}"
LOCK=/tmp/evh-serve.lock
ts() { date -u +%FT%TZ; }

if ! mkdir "$LOCK" 2>/dev/null; then
  holder="$(cat "$LOCK/pid" 2>/dev/null)"
  if [ -n "$holder" ] && kill -0 "$holder" 2>/dev/null; then echo "$(ts) BUSY another update is running (pid $holder)"; exit 0; fi
  rm -rf "$LOCK"; mkdir "$LOCK" || { echo "$(ts) FAIL could not take the lock $LOCK"; exit 1; }
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT

one() {
  local inst=$1 force=${2:-} env="$HERE/instances/$1.env"
  say() { echo "$(ts) [$inst] $*"; }
  [ -f "$env" ] || { say "FAIL no $env"; return 1; }
  local key="$KEYS/${inst}_deploy_key"
  [ -f "$key" ] || { say "FAIL no deploy key at $key"; return 1; }
  local own_ref; own_ref="$(sed -nE 's/^HARNESS_REF=([0-9a-f]{40})$/\1/p' "$env")"
  # EVH_EXTRA_COMPOSE (svc-1's evh-serve.service): docker-compose.front.yml, which publishes catalog and mcp
  local extra=(); [ -n "${EVH_EXTRA_COMPOSE:-}" ] && extra=(-f "$HERE/$EVH_EXTRA_COMPOSE")
  dc() { docker compose -p "$inst" --project-directory "$HERE" -f "$HERE/docker-compose.yml" ${extra[@]+"${extra[@]}"} --env-file "$env" "$@"; }

  local out sha pin deployed ref
  out="$(HARNESS_REF="${own_ref:-none}" dc run --rm -T sync < "$key" 2>&1)" || { say "FAIL sync: $(echo "$out" | tail -2 | tr '\n' ' ')"; return 1; }
  sha="$(sed -n 's/^SHA=//p' <<<"$out")"; pin="$(sed -n 's/^PIN=//p' <<<"$out")"; deployed="$(sed -n 's/^DEPLOYED=//p' <<<"$out")"
  ref="${pin:-$own_ref}"
  [ -n "$ref" ] || { say "FAIL no harness pin: none in pyproject.toml, none in $env"; return 1; }
  export HARNESS_REF="$ref" COMMIT="$sha"

  if ! docker image inspect "local/evh-serve:$ref" >/dev/null 2>&1; then
    say "building the image for harness ${ref:0:8}"
    docker build -q --build-arg HARNESS_REF="$ref" -t "local/evh-serve:$ref" "$HERE" >/dev/null || { say "FAIL image build (harness $ref)"; return 1; }
  fi

  # 0.9.0 renamed the commands (catalog to catalog build, catalog-serve to catalog serve, mcp to mcp serve) and moved
  # the data to format 8. The names follow what the image accepts, not its version: untagged 0.9.0 builds before the
  # rename (fleet's 1267fc7b, 2026-12-27) say 0.9.0 and still take the old names. So 0.8, early-0.9 and 0.9 instances
  # run side by side. Every check runs on the `next` checkout; the served one moves only after them (below). A 0.9
  # project migrates its own repo, with the migration and the pin move in one commit (evh migrate, commit, push).
  local cli
  if docker run --rm --network none "local/evh-serve:$ref" evh catalog-serve --help >/dev/null 2>&1; then
    cli=old; export EVH_CATALOG_BUILD=catalog EVH_CATALOG_SERVE=catalog-serve EVH_MCP_SERVE=mcp
  elif docker run --rm --network none "local/evh-serve:$ref" evh catalog serve --help >/dev/null 2>&1; then
    cli=new; export EVH_CATALOG_BUILD="catalog build" EVH_CATALOG_SERVE="catalog serve" EVH_MCP_SERVE="mcp serve"
    out="$(dc run --rm -T --entrypoint evh catalog-build migrate --check 2>&1)" \
      || { say "FAIL data format behind harness ${ref:0:8}: migrate the project (evh migrate, commit, push); the served commit stays: $(grep -m1 -E "ERROR|format" <<<"$out" || echo "$out" | tail -1)"; return 1; }
  else
    say "FAIL local/evh-serve:${ref:0:8} takes neither catalog-serve nor catalog serve"; return 1
  fi

  local built=""
  if [ "$deployed" != "$sha" ] || [ "$force" = --force ]; then
    out="$(dc run --rm -T catalog-build 2>&1)" || { say "FAIL catalog build at ${sha:0:7}; the served commit stays: $(grep -m1 -E "ERROR|Error" <<<"$out" || echo "$out" | tail -2 | tr '\n' ' ')"; return 1; }
    built=1
  fi
  out="$(dc run --rm -T swap 2>&1)" || { say "FAIL moving the served checkout to ${sha:0:7}: $(echo "$out" | tail -2 | tr '\n' ' ')"; return 1; }
  out="$(dc up -d --quiet-pull catalog mcp ${EVH_EXTRA_COMPOSE:+front} 2>&1)" || { say "FAIL catalog/mcp up: $(echo "$out" | tail -2 | tr '\n' ' ')"; return 1; }
  if [ -n "$built" ]; then say "OK ${deployed:0:7}${deployed:+ }-> ${sha:0:7} (harness ${ref:0:8}, $cli commands)"
  else say "UP TO DATE ${sha:0:7} (harness ${ref:0:8}, $cli commands)"; fi
}

# EVH_VM_URL (svc-1's evh-serve.service): per instance, the time of this attempt and, when it passed, of its last
# success, for the evh-serve-stale alert. An instance that never passed still has its attempt series, so it alerts.
metrics=""
run() {
  local now; now=$(date +%s)
  metrics+="evh_serve_last_attempt_timestamp{catalog=\"$1\"} $now"$'\n'
  if one "$@"; then metrics+="evh_serve_last_success_timestamp{catalog=\"$1\"} $now"$'\n'; return 0; fi
  return 1
}
rc=0
if [ -n "${1:-}" ]; then
  run "$1" "${2:-}" || rc=1
else
  for f in "$HERE"/instances/*.env; do run "$(basename "$f" .env)" || rc=1; done
fi
if [ -n "${EVH_VM_URL:-}" ]; then
  code=$(printf %s "$metrics" | curl -s -m 10 -o /dev/null -w '%{http_code}' --data-binary @- \
    "$EVH_VM_URL?extra_label=service=evh-serve&extra_label=environment=operations&extra_label=host=$(hostname -s)")
  case "$code" in 2??) ;; *) echo "$(ts) WARN metrics push to $EVH_VM_URL: HTTP ${code:-none}" ;; esac
fi
exit $rc
