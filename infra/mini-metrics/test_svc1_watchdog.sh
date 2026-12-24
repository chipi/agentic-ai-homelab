#!/bin/bash
# svc1-watchdog.sh against a fake curl: one Slack post after the 3rd failed check, none before or after, one on
# recovery, a retry when a post fails, and the heartbeat on every run.
#   bash infra/mini-metrics/test_svc1_watchdog.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d "${TMPDIR:-$HOME/.cache}/svc1-watchdog-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/state"
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
# The last argument is the URL; a Slack post records its body, a target answers with the code in $FAKE/code.
url="${@: -1}"; body=""
while [ $# -gt 0 ]; do case "$1" in --data) body="$2"; shift ;; --data-binary) body="$(cat)"; shift ;; esac; shift; done
case "$url" in
  http://slack.test/*) echo "$body" >> "$FAKE/posts"; cat "$FAKE/slack" 2>/dev/null || printf 200 ;;
  http://vm.test/*) echo "$body" > "$FAKE/heartbeat"; printf 204 ;;
  *) cat "$FAKE/code" ;;
esac
EOF
chmod +x "$T/bin/curl"
cat > "$T/env" <<'EOF'
SLACK_WEBHOOK_URL=http://slack.test/hook
WATCHDOG_TARGETS="vm=http://target.test/health"
WATCHDOG_VM_URL=http://vm.test/api/v1/import/prometheus
EOF
export FAKE="$T" WATCHDOG_ENV="$T/env" WATCHDOG_STATE="$T/state" PATH="$T/bin:$PATH"
run() { printf %s "$1" > "$T/code"; bash "$HERE/svc1-watchdog.sh" >> "$T/log"; }
posts() { [ -f "$T/posts" ] && wc -l < "$T/posts" | tr -d ' ' || echo 0; }
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got $2, want $3"; fail=1; fi; }

run 200; run 200
check "healthy: no post" "$(posts)" 0
check "heartbeat pushed" "$(grep -c '^homelab_watchdog_last_run_timestamp ' "$T/heartbeat")" 1
check "target up in heartbeat" "$(grep -c 'homelab_watchdog_target_up{target="vm"} 1' "$T/heartbeat")" 1
run 000; run 503
check "2 failures: no post yet" "$(posts)" 0
run 000
check "3rd failure: one DOWN post" "$(grep -c '"DOWN: vm' "$T/posts")" 1
check "target down in heartbeat" "$(grep -c 'homelab_watchdog_target_up{target="vm"} 0' "$T/heartbeat")" 1
run 000; run 000
check "still down: no second post" "$(posts)" 1
printf 500 > "$T/slack"; run 200
check "recovery post failed: marker kept" "$(test -e "$T/state/vm.alerted" && echo kept || echo gone)" kept
rm "$T/slack"; run 200
check "recovery retried: 2 attempts, the second sent" "$(grep -c '"RECOVERED: vm' "$T/posts")" 2
check "marker cleared" "$(test -e "$T/state/vm.alerted" && echo kept || echo gone)" gone
check "failure count reset" "$(cat "$T/state/vm.fails")" 0
sed -i.bak '/^SLACK_WEBHOOK_URL=/d' "$T/env"; run 000; run 000; run 000
check "no webhook: FAIL logged" "$(grep -c 'FAIL no SLACK_WEBHOOK_URL' "$T/log")" 1
check "no webhook: not marked alerted, so it retries" "$(test -e "$T/state/vm.alerted" && echo kept || echo gone)" gone
[ "$fail" = 0 ] && echo "SVC1 WATCHDOG TEST: PASS" || { echo "SVC1 WATCHDOG TEST: FAIL"; cat "$T/log"; exit 1; }
