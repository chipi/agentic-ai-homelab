#!/bin/bash
# The mini's watchdog for svc-1 (ADR-0016 wave 3). Grafana's alerts run inside the backend, so they cannot say the
# backend is down. Every minute (LaunchDaemon com.homelab.svc1-watchdog) this checks each target's health URL; after
# WATCHDOG_FAILS failed checks in a row it posts to Slack itself, once, and again when the target answers. It pushes
# a heartbeat, homelab_watchdog_last_run_timestamp{box="mini"}, so svc-1's Grafana alerts when the mini goes quiet
# (rule mini-watchdog-stale). Each side watches the other.
#
# Settings in ~/homelab-watchdog.env (mode 600, not in git):
#   SLACK_WEBHOOK_URL   the Slack incoming webhook it posts to
#   WATCHDOG_TARGETS    "name=url name=url ..."; default: svc-1's VictoriaMetrics, Grafana and LiteLLM ports. The mini
#                       reaches svc-1's 18000-18099 directly (tag:homelab-host), not its own Caddy names.
#   WATCHDOG_VM_URL     the import URL for the heartbeat; default: svc-1's VictoriaMetrics
# The mini runs bash 3.2: no associative arrays, no mapfile.
set -u
ENV_FILE="${WATCHDOG_ENV:-$HOME/homelab-watchdog.env}"
# shellcheck source=/dev/null
[ -r "$ENV_FILE" ] && . "$ENV_FILE"
STATE="${WATCHDOG_STATE:-$HOME/.local/state/homelab-watchdog}"
TARGETS="${WATCHDOG_TARGETS:-victoriametrics=http://100.108.94.75:18072/health grafana=http://100.108.94.75:18075/api/health litellm=http://100.108.94.75:18070/health/liveliness}"
VM_URL="${WATCHDOG_VM_URL:-http://100.108.94.75:18072/api/v1/import/prometheus}"
LIMIT="${WATCHDOG_FAILS:-3}"
mkdir -p "$STATE"
ts() { date -u +%FT%TZ; }

post() {
  if [ -z "${SLACK_WEBHOOK_URL:-}" ]; then echo "$(ts) FAIL no SLACK_WEBHOOK_URL in $ENV_FILE, not posted: $1"; return 1; fi
  local code
  code=$(curl -s -m 15 -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
    --data "{\"text\":\"$1\"}" "$SLACK_WEBHOOK_URL")
  [ "$code" = 200 ] || { echo "$(ts) FAIL Slack post HTTP $code, not posted: $1"; return 1; }
}

now=$(date +%s)
metrics="homelab_watchdog_last_run_timestamp $now"$'\n'
for t in $TARGETS; do
  name=${t%%=*}; url=${t#*=}
  code=$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$url")
  fails=$(cat "$STATE/$name.fails" 2>/dev/null || echo 0)
  if [ "$code" = 200 ]; then
    up=1; echo 0 > "$STATE/$name.fails"
    # The marker stays until the recovery post goes out, so a failed post is retried next minute.
    if [ -e "$STATE/$name.alerted" ] && post "RECOVERED: $name answers again ($url). From the mini's svc1-watchdog."; then
      rm -f "$STATE/$name.alerted"; echo "$(ts) RECOVERED $name"
    fi
  else
    up=0; fails=$((fails + 1)); echo "$fails" > "$STATE/$name.fails"
    echo "$(ts) DOWN $name ($url): HTTP $code, $fails in a row"
    if [ "$fails" -ge "$LIMIT" ] && [ ! -e "$STATE/$name.alerted" ] &&
      post "DOWN: $name has failed $fails health checks in a row ($url, last HTTP $code). Grafana cannot alert on this itself. From the mini's svc1-watchdog (infra/mini-metrics)."; then
      touch "$STATE/$name.alerted"
    fi
  fi
  metrics+="homelab_watchdog_target_up{target=\"$name\"} $up"$'\n'
done

code=$(printf %s "$metrics" | curl -s -m 10 -o /dev/null -w '%{http_code}' --data-binary @- \
  "$VM_URL?extra_label=box=mini&extra_label=service=svc1-watchdog&extra_label=environment=operations")
case "$code" in 2??) ;; *) echo "$(ts) WARN heartbeat push to $VM_URL: HTTP $code" ;; esac
exit 0
