#!/bin/bash
# svc-1: Bathys's stage (ADR-0017; operator's go 2026-12-30), on the pattern of Close Listening's (../rehearsal):
#   user stage-bathys (no login shell, no sudo, not in the docker group), lingering, its slice capped at 6 GB and 4 CPUs,
#   below the homelab services for disk I/O, with a bounded process table;
#   its rootless engine (stage-bathys-docker.service), docker context svc1-stage-bathys, publishing on svc-1's tailnet
#   address in Bathys's block 28500-28599 (28500 the web, which Caddy serves as stage-bathys.tail6d0ed4.ts.net);
#   the Actions runner svc-1-stage-bathys (stage-bathys-runner.service), chipi/infra only, label svc1-stage-bathys;
#   the data folders under its home: data/incoming (the operator's starting copy), data/backups, data/secrets (700).
# The Bathys session owns the stack itself (compose, Caddyfile, data); v1.0.0 deploys by hand from its runbook. Idempotent. As root from the deploy checkout:
#   sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/stage-bathys/setup.sh [<token-file>]
# <token-file>: a registration token (one hour, one use), read and then deleted:
#   gh api -X POST repos/chipi/infra/actions/runners/registration-token -q .token
# Ends SETUP PASS or SETUP FAIL.
#
# Undo: systemctl --user -M stage-bathys@ disable --now stage-bathys-runner stage-bathys-docker; delete the runner
#       svc-1-stage-bathys in chipi/infra's Settings → Actions → Runners; loginctl disable-linger stage-bathys;
#       userdel -r stage-bathys (its engine's data, the runner and data/ go with its home);
#       rm -r /etc/systemd/system/user-<uid>.slice.d; the stage-bathys lines in /etc/subuid and /etc/subgid; its uid in
#       ../stage-guard/stage-guard.nft. The packages and dockerd-rootless.sh are shared with ../rehearsal/setup.sh.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; CR="$(cd "$HERE/../../x3/ci-runner" && pwd)"
U=stage-bathys
HOMEDIR=/var/lib/stage-bathys
DATA=$HOMEDIR/data
SUBID_START=500000          # marko 100000-165535, rehearsal 300000, stage-fintel 400000
CPU_QUOTA=400%
MEM_MAX=6G; MEM_HIGH=4G     # web, api, Postgres and the incremental daily detection; the 6.3 GB full detection never runs on the stage
TS_ADDR=100.108.94.75       # svc-1's tailnet address: the block is bound there, never 0.0.0.0
SMOKE_PORT=28599
CTX=svc1-stage-bathys
RUNNER_V=2.338.2            # as ../rehearsal/setup.sh; the runner updates itself
RUNNER_SHA=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40
ROOTLESS_SHA=904c9b9e35f6927c0a5e65afb4d35b6bc9eb1278c878044501281fc728c9be46
REPO=chipi/infra
tok=${1:-}

[ "$(id -u)" -eq 0 ] || { echo "!! must run as root: sudo bash $0"; exit 1; }
[ "$(hostname -s)" = svc-1 ] || { echo "!! this is svc-1's stage host; this is $(hostname -s)"; exit 1; }
fail=0
ok()   { echo "OK    $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
step() { echo "==    $*"; }

step "the rootless prerequisites (installed by ../rehearsal/setup.sh; checked, not reinstalled)"
command -v rootlesskit >/dev/null && command -v newuidmap >/dev/null && command -v slirp4netns >/dev/null \
  && ok "rootlesskit, newuidmap, slirp4netns" || bad "a rootless package is missing: run ../rehearsal/setup.sh's package step"
[ "$(sha256sum /usr/local/bin/dockerd-rootless.sh 2>/dev/null | cut -d' ' -f1)" = "$ROOTLESS_SHA" ] \
  || { [ "$(sha256sum "$CR/dockerd-rootless.sh" | cut -d' ' -f1)" = "$ROOTLESS_SHA" ] && install -m 755 -o root -g root "$CR/dockerd-rootless.sh" /usr/local/bin/dockerd-rootless.sh; }
[ "$(sha256sum /usr/local/bin/dockerd-rootless.sh 2>/dev/null | cut -d' ' -f1)" = "$ROOTLESS_SHA" ] && ok "/usr/local/bin/dockerd-rootless.sh, checksum-pinned" || bad "dockerd-rootless.sh checksum"

step "user $U"
id "$U" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$HOMEDIR" --shell /usr/sbin/nologin "$U"
chmod 750 "$HOMEDIR"
UID_R=$(id -u "$U")
id -nG "$U" | tr ' ' '\n' | grep -qx docker && bad "$U is in the docker group" || ok "$U uid $UID_R, groups: $(id -nG "$U")"
for f in /etc/subuid /etc/subgid; do grep -q "^$U:" "$f" || echo "$U:$SUBID_START:65536" >> "$f"; done
ok "subordinate ids: $(grep "^$U:" /etc/subuid)"

step "the cap: $CPU_QUOTA CPU, $MEM_MAX memory, IOWeight 25, TasksMax 8192"
d=/etc/systemd/system/user-$UID_R.slice.d; mkdir -p "$d"
printf '# Bathys stage (ADR-0017 rule 5): infra/optiplex/stage-bathys/setup.sh\n[Slice]\nCPUQuota=%s\nMemoryMax=%s\nMemoryHigh=%s\nIOWeight=25\nTasksMax=8192\n' \
  "$CPU_QUOTA" "$MEM_MAX" "$MEM_HIGH" > "$d/50-stage-bathys-cap.conf"
systemctl daemon-reload
ok "$(systemctl show "user-$UID_R.slice" -p MemoryMax -p CPUQuotaPerSecUSec -p IOWeight -p TasksMax | tr '\n' ' ')"

step "linger, and the user units"
loginctl enable-linger "$U"
for i in $(seq 20); do [ -S "/run/user/$UID_R/bus" ] && break; sleep 0.5; done
[ -S "/run/user/$UID_R/bus" ] && ok "user manager up" || bad "no user manager for $U"
UD="$HOMEDIR/.config/systemd/user"
install -d -m 755 -o "$U" -g "$U" "$HOMEDIR/.config" "$HOMEDIR/.config/systemd" "$UD"
install -m 644 -o "$U" -g "$U" "$HERE/stage-bathys-docker.service" "$HERE/stage-bathys-runner.service" "$UD/"
UC() { systemctl --user -M "$U@" "$@"; }
AS() { sudo -u "$U" env HOME="$HOMEDIR" XDG_RUNTIME_DIR="/run/user/$UID_R" "$@"; }
UC daemon-reload
UC enable --now stage-bathys-docker.service >/dev/null 2>&1
SOCK=/run/user/$UID_R/docker.sock
for i in $(seq 40); do [ -S "$SOCK" ] && break; sleep 1; done
AS docker -H "unix://$SOCK" info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -q rootless && ok "rootless engine up ($SOCK)" || bad "no rootless engine (journalctl _UID=$UID_R -n 30)"
AS docker context inspect "$CTX" >/dev/null 2>&1 || AS docker context create "$CTX" --docker "host=unix://$SOCK" >/dev/null
[ "$(AS docker context inspect "$CTX" --format '{{.Endpoints.docker.Host}}' 2>/dev/null)" = "unix://$SOCK" ] && ok "docker context $CTX" || bad "docker context $CTX"

step "the data folders: $DATA/{incoming,backups,secrets}"
install -d -m 750 -o "$U" -g "$U" "$DATA" "$DATA/backups"
install -d -m 700 -o "$U" -g "$U" "$DATA/secrets"
# The operator copies the starting data in as marko (scp/rsync), so incoming is marko's, readable by the stage user
install -d -m 750 -o marko -g "$U" "$DATA/incoming"
setfacl -m u:marko:x "$HOMEDIR" "$DATA" 2>/dev/null || chmod o+x "$HOMEDIR" "$DATA"
ok "$(stat -c '%A %U:%G %n' "$DATA/incoming" "$DATA/backups" "$DATA/secrets" | tr '\n' ';')"

step "smoke: a container publishes $TS_ADDR:$SMOKE_PORT (the tailnet address), reachable from the host"
AS docker --context "$CTX" rm -f stage-bathys-smoke >/dev/null 2>&1
if AS docker --context "$CTX" run -d --name stage-bathys-smoke -p "$TS_ADDR:$SMOKE_PORT:80" nginx:alpine >/dev/null 2>&1; then
  for i in $(seq 15); do c=$(curl -s -o /dev/null -w '%{http_code}' -m 2 "http://$TS_ADDR:$SMOKE_PORT/"); [ "$c" = 200 ] && break; sleep 1; done
  [ "$c" = 200 ] && ok "$TS_ADDR:$SMOKE_PORT -> the container (200)" || bad "$TS_ADDR:$SMOKE_PORT not reached ($c)"
  c=$(curl -s -o /dev/null -w '%{http_code}' -m 2 "http://127.0.0.1:$SMOKE_PORT/")
  [ "$c" = 000 ] && ok "not on 127.0.0.1:$SMOKE_PORT (bound to the tailnet address only)" || bad "127.0.0.1:$SMOKE_PORT answered $c"
else bad "no container on the engine"; fi
AS docker --context "$CTX" rm -f stage-bathys-smoke >/dev/null 2>&1
AS docker --context "$CTX" image rm nginx:alpine >/dev/null 2>&1

step "the Actions runner $RUNNER_V in $HOMEDIR/actions-runner"
RD=$HOMEDIR/actions-runner
if [ ! -x "$RD/run.sh" ]; then
  t=$(mktemp -d)
  curl -fsSL -o "$t/r.tgz" "https://github.com/actions/runner/releases/download/v$RUNNER_V/actions-runner-linux-x64-$RUNNER_V.tar.gz" \
    && echo "$RUNNER_SHA  $t/r.tgz" | sha256sum -c --status \
    && install -d -m 755 -o "$U" -g "$U" "$RD" && tar -C "$RD" -xzf "$t/r.tgz" && chown -R "$U:$U" "$RD" \
    && ok "actions-runner $RUNNER_V, sha256-verified" || bad "the runner download or its checksum"
  rm -rf "$t"
else ok "actions-runner already in $RD"; fi
if [ -n "$tok" ]; then
  [ -s "$tok" ] || { bad "no token in $tok"; tok=""; }
fi
if [ -n "$tok" ]; then
  UC stop stage-bathys-runner.service >/dev/null 2>&1
  if (cd "$RD" && AS ./config.sh --unattended --replace --url "https://github.com/$REPO" --token "$(cat "$tok")" \
        --name svc-1-stage-bathys --labels svc1-stage-bathys --work _work >/dev/null 2>&1); then ok "registered svc-1-stage-bathys to $REPO"
  else bad "config.sh (the token is one hour, one use)"; fi
  rm -f "$tok"
fi
if [ -f "$RD/.runner" ]; then
  UC enable --now stage-bathys-runner.service >/dev/null 2>&1; sleep 5
  UC is-active -q stage-bathys-runner.service && ok "stage-bathys-runner.service active" || bad "stage-bathys-runner.service (journalctl _UID=$UID_R -n 30)"
else echo "      not registered yet: run again with a token file"; fi

echo
[ "$fail" = 0 ] && echo "SETUP PASS — svc-1 stage-bathys (uid $UID_R)" || echo "SETUP FAIL — fix the FAIL lines and run again"
exit $fail
