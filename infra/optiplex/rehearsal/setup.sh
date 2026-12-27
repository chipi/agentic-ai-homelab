#!/bin/bash
# svc-1: the host for Close Listening's release load gate (Player's scripts/load_gate/gate.py; chipi/closelistening-
# integration's release run; operator 2026-12-23: on svc-1, not ci-1, whose own CI load passes the gate's guard of
# 16). The gate drives an engine by a named docker context and reaches its api on the host's 127.0.0.1, so it runs
# natively, not in a runner container:
#   user rehearsal (no sudo, not in the docker group), capped at the P-cores 0-11 and 24 GB, so the gate's load
#   stays under its guard and svc-1's services keep the E-cores and the rest of the memory;
#   its rootless engine (rehearsal-docker.service), docker context svc1-rehearsal;
#   the Actions runner as its user unit (rehearsal-runner.service), registered to chipi/closelistening-integration
#   only, labels self-hosted, svc1-rehearsal;
#   the corpus Postgres as prod's (docker-compose.postgres.yml, prod's roles.sql), the volume rhx-corpus, and
#   /srv/rehearsal/{assets,search-index,secrets}. The data comes from infra's refresh.
# Idempotent. As root from the deploy checkout:
#   sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/rehearsal/setup.sh <roles.sql> [<token-file>]
# <roles.sql>: chipi/infra infra/postgres/roles.sql (private repo, so the agent copies it in), applied to the
# closelistening database with fresh passwords. <token-file>: a registration token (one hour, one use):
#   gh api -X POST repos/chipi/closelistening-integration/actions/runners/registration-token -q .token
# Ends SETUP PASS or SETUP FAIL.
#
# Undo: systemctl --user -M rehearsal@ disable --now rehearsal-runner rehearsal-docker; delete the runner
#       svc-1-rehearsal in the repo's Settings → Actions → Runners; loginctl disable-linger rehearsal;
#       userdel -r rehearsal (its engine's data, the runner, the Postgres and rhx-corpus go with its home);
#       rm -r /srv/rehearsal /etc/systemd/system/user-<uid>.slice.d/50-rehearsal-cap.conf; the rehearsal lines
#       in /etc/subuid and /etc/subgid. The packages and dockerd-rootless.sh are shared with ci-runner-setup.sh.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; CR="$(cd "$HERE/../../x3/ci-runner" && pwd)"
U=rehearsal
HOMEDIR=/var/lib/rehearsal
SRV=/srv/rehearsal
SUBID_START=300000          # marko holds 100000-165535; gh-runner 200000 on the CI boxes
CPU_SET=0-11; CPU_QUOTA=1200%   # the P-cores (lscpu: cores 0-5, 4.6 GHz); 12-19 are the E-cores
MEM_MAX=24G; MEM_HIGH=21G
CTX=svc1-rehearsal
RUNNER_V=2.338.2            # as infra/x3/ci-runner/Dockerfile
RUNNER_SHA=baebf204307bac6193480852732f0aba2ae97b6c5597c244f4d5558390147c40   # actions-runner-linux-x64-2.338.2.tar.gz, from the release notes
ROOTLESS_SHA=904c9b9e35f6927c0a5e65afb4d35b6bc9eb1278c878044501281fc728c9be46   # as ci-runner-setup.sh
REPO=chipi/closelistening-integration
roles=${1:?usage: setup.sh <roles.sql> [<token-file>]}; tok=${2:-}

[ "$(id -u)" -eq 0 ] || { echo "!! must run as root: sudo bash $0"; exit 1; }
[ "$(hostname -s)" = svc-1 ] || { echo "!! this is svc-1's rehearsal host; this is $(hostname -s)"; exit 1; }
[ -s "$roles" ] && grep -q "ALTER ROLE corpus_ro   SET statement_timeout" "$roles" || { echo "!! $roles is not chipi/infra's roles.sql"; exit 1; }
fail=0
ok()   { echo "OK    $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
step() { echo "==    $*"; }
put() { local t rc; t=$(mktemp) || return 1; cat > "$t" && install -m "$1" -o "$U" -g "$U" "$t" "$2"; rc=$?; rm -f "$t"; return $rc; }

# The rootless prerequisites, as ci-runner-setup.sh has them (its comments give the reasons; keep the two alike)
step "packages: rootlesskit, newuidmap, slirp4netns, dbus-user-session"
apt-get install -y -qq slirp4netns dbus-user-session docker-ce-rootless-extras uidmap >/dev/null 2>&1
command -v rootlesskit >/dev/null && command -v newuidmap >/dev/null && ok "rootlesskit $(rootlesskit --version | head -1)" || bad "apt: the rootless packages"
step "AppArmor for rootlesskit (the distro's profile when there is one)"
if RK=$(readlink -f "$(command -v rootlesskit)") && [ -n "$RK" ]; then
  OURS=/etc/apparmor.d/$(echo "${RK#/}" | tr / .)
  if [ -f /etc/apparmor.d/rootlesskit ] && grep -q "profile rootlesskit $RK " /etc/apparmor.d/rootlesskit; then
    apparmor_parser -r /etc/apparmor.d/rootlesskit && ok "the distro's /etc/apparmor.d/rootlesskit covers $RK" || bad "apparmor_parser -r /etc/apparmor.d/rootlesskit"
  else
    printf 'abi <abi/4.0>,\ninclude <tunables/global>\n\n%s flags=(unconfined) {\n  userns,\n\n  include if exists <local/%s>\n}\n' "$RK" "$(basename "$OURS")" > "$OURS"
    apparmor_parser -r "$OURS" && ok "$OURS" || bad "apparmor_parser -r $OURS"
  fi
else bad "no rootlesskit"; fi
step "dockerd-rootless.sh (Docker's own, checksum-pinned)"
[ "$(sha256sum "$CR/dockerd-rootless.sh" | cut -d' ' -f1)" = "$ROOTLESS_SHA" ] \
  && install -m 755 -o root -g root "$CR/dockerd-rootless.sh" /usr/local/bin/dockerd-rootless.sh && ok "/usr/local/bin/dockerd-rootless.sh" || bad "dockerd-rootless.sh checksum"

step "user $U (no login shell, no sudo, not in the docker group)"
id "$U" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$HOMEDIR" --shell /usr/sbin/nologin "$U"
UID_R=$(id -u "$U")
id -nG "$U" | tr ' ' '\n' | grep -qx docker && bad "$U is in the docker group" || ok "$U uid $UID_R, groups: $(id -nG "$U")"
for f in /etc/subuid /etc/subgid; do grep -q "^$U:" "$f" || echo "$U:$SUBID_START:65536" >> "$f"; done
ok "subordinate ids: $(grep "^$U:" /etc/subuid)"

step "the cap: $CPU_QUOTA CPU on CPUs $CPU_SET, $MEM_MAX memory"
d=/etc/systemd/system/user-$UID_R.slice.d; mkdir -p "$d"
printf '[Slice]\nCPUQuota=%s\nAllowedCPUs=%s\nMemoryMax=%s\nMemoryHigh=%s\n' "$CPU_QUOTA" "$CPU_SET" "$MEM_MAX" "$MEM_HIGH" > "$d/50-rehearsal-cap.conf"
systemctl daemon-reload
ok "$(systemctl show "user-$UID_R.slice" -p AllowedCPUs -p MemoryMax | tr '\n' ' ')"

step "linger, and the user units"
loginctl enable-linger "$U"
for i in $(seq 20); do [ -S "/run/user/$UID_R/bus" ] && break; sleep 0.5; done
[ -S "/run/user/$UID_R/bus" ] && ok "user manager up" || bad "no user manager for $U"
eff=$(cat "/sys/fs/cgroup/user.slice/user-$UID_R.slice/cpuset.cpus.effective" 2>/dev/null)
[ "$eff" = "$CPU_SET" ] && ok "cpuset.cpus.effective $eff" || bad "cpuset.cpus.effective is '$eff', not $CPU_SET"
UD="$HOMEDIR/.config/systemd/user"
install -d -m 755 -o "$U" -g "$U" "$HOMEDIR/.config" "$HOMEDIR/.config/systemd" "$UD"
install -m 644 -o "$U" -g "$U" "$HERE/rehearsal-docker.service" "$HERE/rehearsal-runner.service" "$UD/"
UC() { systemctl --user -M "$U@" "$@"; }
AS() { sudo -u "$U" env HOME="$HOMEDIR" XDG_RUNTIME_DIR="/run/user/$UID_R" "$@"; }
UC daemon-reload
UC enable --now rehearsal-docker.service >/dev/null 2>&1
SOCK=/run/user/$UID_R/docker.sock
for i in $(seq 40); do [ -S "$SOCK" ] && break; sleep 1; done
AS docker -H "unix://$SOCK" info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -q rootless && ok "rootless engine up ($SOCK)" || bad "no rootless engine (journalctl _UID=$UID_R -n 30)"
AS docker context inspect "$CTX" >/dev/null 2>&1 || AS docker context create "$CTX" --docker "host=unix://$SOCK" >/dev/null
[ "$(AS docker context inspect "$CTX" --format '{{.Endpoints.docker.Host}}' 2>/dev/null)" = "unix://$SOCK" ] && ok "docker context $CTX" || bad "docker context $CTX"

step "the data folders: $SRV/{assets,search-index,secrets}"
install -d -m 755 -o "$U" -g "$U" "$SRV" "$SRV/assets" "$SRV/search-index"
install -d -m 700 -o "$U" -g "$U" "$SRV/secrets"
ok "$(ls -ld "$SRV/secrets" | cut -d' ' -f1) $SRV/secrets"

step "smoke: a container on the engine publishes 127.0.0.1:28399, reachable from the host"
AS docker --context "$CTX" rm -f rehearsal-smoke >/dev/null 2>&1
if AS docker --context "$CTX" run -d --name rehearsal-smoke -p 127.0.0.1:28399:80 nginx:alpine >/dev/null 2>&1; then
  for i in $(seq 15); do c=$(curl -s -o /dev/null -w '%{http_code}' -m 2 http://127.0.0.1:28399/); [ "$c" = 200 ] && break; sleep 1; done
  [ "$c" = 200 ] && ok "host 127.0.0.1:28399 -> the container (200)" || bad "host loopback not reached ($c)"
else bad "no container on the engine"; fi
AS docker --context "$CTX" rm -f rehearsal-smoke >/dev/null 2>&1

step "the corpus Postgres (prod's image, settings and roles), rhx-postgres-postgres-1 on rhx-db, and the volume rhx-corpus"
PGENV=$SRV/secrets/pg.env
if [ ! -s "$PGENV" ]; then
  { for r in PG_SUPERUSER_PASSWORD PW_MIGRATOR PW_PLAYER_RW PW_OPERATOR_RW PW_PIPELINE_RW PW_CORPUS_RO PW_MONITOR; do
      printf '%s=%s\n' "$r" "$(openssl rand -hex 24)"; done; } | put 600 "$PGENV"
fi
AS docker --context "$CTX" volume inspect rhx-corpus >/dev/null 2>&1 || AS docker --context "$CTX" volume create rhx-corpus >/dev/null
AS docker --context "$CTX" compose -p rhx-postgres -f "$HERE/docker-compose.postgres.yml" --env-file "$PGENV" up -d --quiet-pull >/dev/null 2>&1
for i in $(seq 60); do [ "$(AS docker --context "$CTX" inspect rhx-postgres-postgres-1 --format '{{.State.Health.Status}}' 2>/dev/null)" = healthy ] && break; sleep 2; done
if [ "$(AS docker --context "$CTX" inspect rhx-postgres-postgres-1 --format '{{.State.Health.Status}}' 2>/dev/null)" = healthy ]; then
  ok "rhx-postgres-postgres-1 healthy"
  set -a; . "$PGENV"; set +a
  # The passwords as psql variables on stdin, never on a command line (ps shows those)
  if { for v in migrator player_rw operator_rw pipeline_rw corpus_ro monitor; do
         V="PW_${v^^}"; printf "\\set pw_%s '%s'\n" "$v" "${!V}"; done; cat "$roles"; } \
     | AS docker --context "$CTX" exec -i rhx-postgres-postgres-1 psql -q -U postgres -d closelistening >/dev/null; then
    got=$(AS docker --context "$CTX" exec rhx-postgres-postgres-1 psql -At -U postgres -d postgres -c \
      "select rolconnlimit||' '||array_to_string(rolconfig,',') from pg_roles where rolname='corpus_ro'")
    [ "$got" = "24 statement_timeout=5s,idle_in_transaction_session_timeout=60s,plan_cache_mode=force_custom_plan" ] \
      && ok "roles.sql applied; corpus_ro: limit $got" || bad "corpus_ro settings are '$got'"
  else bad "roles.sql failed"; fi
  printf 'postgresql://corpus_ro:%s@postgres:5432/rhx_clone_rebuild4' "$PW_CORPUS_RO" | put 600 "$SRV/secrets/podcast_database_corpus_ro_url" \
    && ok "$SRV/secrets/podcast_database_corpus_ro_url (mode 600; the database comes with the refresh)" || bad "the corpus_ro URL file"
  # The migrator's, for a schema upgrade of the clone before a load gate (a tool takes it by path, never sourced)
  printf 'postgresql://migrator:%s@postgres:5432/rhx_clone_rebuild4' "$PW_MIGRATOR" | put 600 "$SRV/secrets/podcast_database_migrator_url" \
    && ok "$SRV/secrets/podcast_database_migrator_url (mode 600)" || bad "the migrator URL file"
  unset PG_SUPERUSER_PASSWORD PW_MIGRATOR PW_PLAYER_RW PW_OPERATOR_RW PW_PIPELINE_RW PW_CORPUS_RO PW_MONITOR
else bad "rhx-postgres-postgres-1 not healthy"; fi

step "the Actions runner $RUNNER_V in $HOMEDIR/actions-runner"
RD=$HOMEDIR/actions-runner
if [ "$(AS "$RD/bin/Runner.Listener" --version 2>/dev/null)" != "$RUNNER_V" ]; then
  t=$(mktemp -d)
  curl -fsSL -o "$t/r.tgz" "https://github.com/actions/runner/releases/download/v$RUNNER_V/actions-runner-linux-x64-$RUNNER_V.tar.gz" \
    && echo "$RUNNER_SHA  $t/r.tgz" | sha256sum -c --status \
    && install -d -m 755 -o "$U" -g "$U" "$RD" && tar -C "$RD" -xzf "$t/r.tgz" && chown -R "$U:$U" "$RD" \
    && ok "actions-runner $RUNNER_V, sha256-verified" || bad "the runner download or its checksum"
  rm -rf "$t"
  "$RD/bin/installdependencies.sh" >/dev/null 2>&1 && ok "its dependencies (installdependencies.sh)" || bad "installdependencies.sh"
else ok "actions-runner $RUNNER_V already in $RD"; fi
if [ -n "$tok" ]; then
  [ -s "$tok" ] || { bad "no token in $tok"; tok=""; }
fi
if [ -n "$tok" ]; then
  UC stop rehearsal-runner.service >/dev/null 2>&1
  if (cd "$RD" && AS ./config.sh --unattended --replace --url "https://github.com/$REPO" --token "$(cat "$tok")" \
        --name svc-1-rehearsal --labels svc1-rehearsal --work _work >/dev/null 2>&1); then ok "registered svc-1-rehearsal to $REPO"
  else bad "config.sh (the token is one hour, one use)"; fi
  rm -f "$tok"
fi
if [ -f "$RD/.runner" ]; then
  UC enable --now rehearsal-runner.service >/dev/null 2>&1; sleep 5
  UC is-active -q rehearsal-runner.service && ok "rehearsal-runner.service active" || bad "rehearsal-runner.service (journalctl _UID=$UID_R -n 30)"
else echo "      not registered yet: run again with a token file"; fi

echo
[ "$fail" = 0 ] && echo "SETUP PASS — svc-1 rehearsal host" || echo "SETUP FAIL — fix the FAIL lines and run again"
exit $fail
