#!/bin/bash
# ci-1 — the CI box of RFC-0011 B2: self-hosted GitHub Actions runners for the private repos, the port of
# infra/x3/x3-ci-runner-setup.sh to Ubuntu (26.04 on ci-1; 24.04 also). A service user `gh-runner` outside the docker group, and per
# runner a container on its own rootless Docker engine. The files are the X3's (infra/x3/ci-runner/), used
# from there. The whole box is for CI, so the cap is the machine minus a reserve for the host: all logical CPUs
# but 2, all memory but 3 GB. The system engine is never touched.
#
# Idempotent. Run as root from the deploy checkout, after bootstrap.sh ci-1; run it again after the RAM
# goes from 16 to 32 GB, which re-sizes the cap:
#   sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/ci-runner-setup.sh
# Then register a runner per repo with ../x3/ci-runner/register.sh (it prints the next step).
#
# Two pools, each its own user (2026-12-27, the operator's yes to infra's plan): every job runs as root in its
# container, and that root is its user's uid on the host, so jobs of one user can read each other's work folders.
# chipi/infra's runners hold prod's SSH key and the backup repo's token, so they get a user of their own:
#   sudo CI_POOL=infra bash …/ci-runner-setup.sh          # gh-runner-infra, /var/lib/gh-runner-infra, 3 slots
#   sudo CI_RUNNER_USER=gh-runner-infra bash ../x3/ci-runner/register.sh infra <n> <token-file>
# The default pool (gh-runner) keeps every other repo.
#
# Undo: for each instance, systemctl --user -M gh-runner@ disable --now ci-runner@<instance>
#       docker@<instance>, and delete the runner in the repo's Settings → Actions → Runners; then
#       loginctl disable-linger gh-runner; umount /var/lib/gh-runner/ci-runner, its /etc/fstab line and
#       /srv/ci-runner.xfs (copy the folder back to ext4 first if gh-runner stays);
#       userdel -r gh-runner; remove /etc/systemd/system/user-<uid>.slice.d/50-ci-cap.conf,
#       /usr/local/bin/dockerd-rootless.sh, /etc/ci-runner, /etc/apparmor.d/usr.bin.rootlesskit if this
#       script wrote it (apparmor_parser -R it first; not the distro's /etc/apparmor.d/rootlesskit) and the gh-runner lines in /etc/subuid and /etc/subgid;
#       apt-get purge slirp4netns dbus-user-session (docker-ce-rootless-extras stays with bootstrap.sh).
#       The infra pool: the same steps with gh-runner-infra, /var/lib/gh-runner-infra, /srv/ci-runner-infra.xfs and
#       /srv/ci-runner-src-infra; then register infra's runners in the default pool again.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; CR="$(cd "$HERE/../x3/ci-runner" && pwd)"
POOL=${CI_POOL:-default}
case "$POOL" in
  default) U=gh-runner; HOMEDIR=/var/lib/gh-runner; SUBID_START=200000   # the operator holds 100000-165535
           RFS_IMG=/srv/ci-runner.xfs; RFS_GB=240; SLOTS_POOL=""; SRC_DIR=/srv/ci-runner-src; CPUS_POOL=""; MEM_POOL_MB="" ;;
  # infra: 3 runners; the restore check peaks at about 42 GB in its work folder (infra, 2026-12-27), so its image
  # holds that beside the 3 caches. Its cap is a share of the same CPUs: it never needs the box.
  infra)   U=gh-runner-infra; HOMEDIR=/var/lib/gh-runner-infra; SUBID_START=270000
           RFS_IMG=/srv/ci-runner-infra.xfs; RFS_GB=120; SLOTS_POOL=3; SRC_DIR=/srv/ci-runner-src-infra; CPUS_POOL=6; MEM_POOL_MB=8192 ;;
  *) echo "!! CI_POOL is default or infra, not $POOL"; exit 1 ;;
esac
ROOTLESS_SHA=904c9b9e35f6927c0a5e65afb4d35b6bc9eb1278c878044501281fc728c9be46   # moby docker-v29.7.2 contrib/dockerd-rootless.sh
HOST_CPUS=2          # logical CPUs left to the host: the two highest-numbered, the E-cores of a 13th-gen part
HOST_MEM_MB=3072
# RFS_IMG, the runner folder's XFS image (reflink for the venv cache; sparse), and RFS_GB, the cache caps
# (16 x CI_CACHE_GB 12) plus the work folders of 5 jobs, come from the pool above.
SLOTS=${SLOTS_POOL:-8}              # since 2026-12-23: at full clock (the charger swap) Player's suite took 27 min here against 29 on a quiet X3, CPU pressure near 0; 30 days of busy CI ran at most 7 jobs at once 95% of the time. It was 5 from 2026-12-21, when ci-1 ran at 800 MHz behind a barrel converter (docs/wip/optiplex-rollout.md)
LABEL=linux-x64      # RFC-0011 items 7-8: the capability label, not a machine label
# The disk budget (item 21) is per runner: a cache cap and an engine cap, which entrypoint.sh enforces at every
# container start (CI_CACHE_GB, CI_ENGINE_GB). The box has 512 GB, not the RFC's 1 TB, so the caps come from the
# disk: what is left after the system's share and 80 GB that must stay free, over the 16 runners of item 26
# (player 5, common 3, infra 3, integration 3, studio 2), split 60/40 between caches and engines.
RUNNERS_MAX=16
SYSTEM_GB=40         # the OS, the system engine, the journal, the deploy checkout
FREE_GB=80

[ "$(id -u)" -eq 0 ] || { echo "!! must run as root: sudo bash $0"; exit 1; }
[ "$(hostname -s)" = ci-1 ] || { echo "!! this is the CI box's setup; the host is $(hostname -s), not ci-1 (bootstrap.sh ci-1 sets the name)"; exit 1; }
fail=0
ok()   { echo "OK    $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
step() { echo "==    $*"; }
# Writes stdin to $2 as the runner user, mode $1, through a temp file: Ubuntu 26.04's install (uutils 0.10)
# exits 1 "No such file or directory" when /dev/stdin replaces an existing file (ci-1, 2026-12-21: the slots
# drop-in stayed at 5 while the setup said 8).
put() { local t rc; t=$(mktemp) || return 1; cat > "$t" && install -m "$1" -o "$U" -g "$U" "$t" "$2"; rc=$?; rm -f "$t"; return $rc; }

# The cap, from this machine
mapfile -t cpus < <(lscpu -p=CPU | grep -v '^#' | sort -n)
ncpu=${#cpus[@]}
if [ "$ncpu" -ge $((HOST_CPUS + 2)) ] && [ "${cpus[0]}" = 0 ] && [ "${cpus[ncpu - 1]}" = $((ncpu - 1)) ]; then
  CPU_QUOTA="$(( ${CPUS_POOL:-$((ncpu - HOST_CPUS))} * 100 ))%"
  CPU_SET="0-$((ncpu - HOST_CPUS - 1))"
else
  echo "!! lscpu lists $ncpu CPUs (${cpus[*]:0:3}…): expected 0..N-1 with N >= $((HOST_CPUS + 2)), so no cap can be computed"; exit 1
fi
mem_mb=$(( $(awk '/^MemTotal:/ { print $2 }' /proc/meminfo) / 1024 ))
MEM_MAX_MB=${MEM_POOL_MB:-$(( mem_mb - HOST_MEM_MB ))}
[ "$MEM_MAX_MB" -ge 4096 ] || { echo "!! $mem_mb MB of memory leaves $MEM_MAX_MB MB for CI after the host's $HOST_MEM_MB: too little"; exit 1; }
MEM_HIGH_MB=$(( MEM_MAX_MB * 7 / 8 ))

step "packages (apt): rootlesskit from docker-ce-rootless-extras, newuidmap from uidmap, slirp4netns, dbus-user-session"
apt-get install -y -qq slirp4netns dbus-user-session docker-ce-rootless-extras uidmap >/dev/null 2>&1
if command -v rootlesskit >/dev/null && command -v newuidmap >/dev/null && command -v slirp4netns >/dev/null; then
  ok "rootlesskit $(rootlesskit --version | head -1), slirp4netns $(slirp4netns --version | head -1), $(dockerd --version)"
else
  bad "apt: rootlesskit, newuidmap or slirp4netns missing (run bootstrap.sh ci-1 first, or: apt-get install slirp4netns dbus-user-session docker-ce-rootless-extras uidmap)"
fi

step "AppArmor: Ubuntu (24.04 and later) denies a user namespace to unconfined programs; rootlesskit needs a profile that allows it"
# 26.04's apparmor package ships one (/etc/apparmor.d/rootlesskit). A second profile for the same path makes the two
# conflict, neither attaches, and rootlesskit fails with "fork/exec /proc/self/exe: operation not permitted"
# (ci-1, 2026-12-21). So: the distro's profile when there is one, ours only when there is none.
if RK=$(readlink -f "$(command -v rootlesskit)") && [ -n "$RK" ]; then
  OURS=/etc/apparmor.d/$(echo "${RK#/}" | tr / .)
  if [ -f /etc/apparmor.d/rootlesskit ] && grep -q "profile rootlesskit $RK " /etc/apparmor.d/rootlesskit; then
    if [ -f "$OURS" ]; then apparmor_parser -R "$OURS" >/dev/null 2>&1; rm -f "$OURS"; fi
    apparmor_parser -r /etc/apparmor.d/rootlesskit && ok "the distro's /etc/apparmor.d/rootlesskit covers $RK" || bad "apparmor_parser -r /etc/apparmor.d/rootlesskit"
  else
    printf 'abi <abi/4.0>,\ninclude <tunables/global>\n\n%s flags=(unconfined) {\n  userns,\n\n  include if exists <local/%s>\n}\n' "$RK" "$(basename "$OURS")" > "$OURS"
    apparmor_parser -r "$OURS" && ok "$OURS" || bad "apparmor_parser -r $OURS"
  fi
  echo "      kernel.apparmor_restrict_unprivileged_userns=$(sysctl -n kernel.apparmor_restrict_unprivileged_userns 2>/dev/null || echo absent)"
else
  bad "no rootlesskit, so no AppArmor profile for it"
fi

step "dockerd-rootless.sh (Docker's own, checksum-pinned)"
if [ "$(sha256sum "$CR/dockerd-rootless.sh" | cut -d' ' -f1)" = "$ROOTLESS_SHA" ]; then
  install -m 755 -o root -g root "$CR/dockerd-rootless.sh" /usr/local/bin/dockerd-rootless.sh && ok "/usr/local/bin/dockerd-rootless.sh"
else
  bad "dockerd-rootless.sh does not match its pinned checksum"
fi

step "user $U (no login shell, not in the docker group)"
id "$U" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$HOMEDIR" --shell /usr/sbin/nologin "$U"
UID_R=$(id -u "$U")
# Its home is its own: another pool's jobs (a different uid) must not read its work folders or engine data
chmod 700 "$HOMEDIR" && ok "$HOMEDIR mode 700"
if id -nG "$U" | tr ' ' '\n' | grep -qx docker; then bad "$U is in the docker group"; else ok "$U uid $UID_R, groups: $(id -nG "$U")"; fi
for f in /etc/subuid /etc/subgid; do
  grep -q "^$U:" "$f" || echo "$U:$SUBID_START:65536" >> "$f"
done
ok "subordinate ids: $(grep "^$U:" /etc/subuid)"

step "the cap: everything $U runs shares $CPU_QUOTA CPU on CPUs $CPU_SET and ${MEM_MAX_MB}M memory (of $ncpu CPUs and ${mem_mb}M)"
d=/etc/systemd/system/user-$UID_R.slice.d
mkdir -p "$d"
printf '[Slice]\nCPUQuota=%s\nAllowedCPUs=%s\nMemoryMax=%sM\nMemoryHigh=%sM\n' "$CPU_QUOTA" "$CPU_SET" "$MEM_MAX_MB" "$MEM_HIGH_MB" > "$d/50-ci-cap.conf"
systemctl daemon-reload
ok "$(systemctl show "user-$UID_R.slice" -p CPUQuotaPerSecUSec -p AllowedCPUs -p MemoryMax | tr '\n' ' ')"

step "this box's runner settings: /etc/ci-runner/host.env (name prefix, label, disk caps), root-owned"
# The name and label are written whatever the disk says: without the file register.sh would name a runner x3-…
install -d -m 755 /etc/ci-runner
size_gb=$(( $(df -B1 --output=size "$HOMEDIR" | tail -1) >> 30 ))
per=$(( (size_gb - SYSTEM_GB - FREE_GB) / RUNNERS_MAX ))
CACHE_GB=$(( per * 6 / 10 )); ENGINE_GB=$(( per - CACHE_GB ))
printf 'CI_RUNNER_PREFIX=%s\nRUNNER_LABELS=%s\n' ci-1 "$LABEL" > /etc/ci-runner/host.env
if [ "$CACHE_GB" -ge 8 ] && [ "$ENGINE_GB" -ge 6 ]; then
  printf 'CI_CACHE_GB=%s\nCI_ENGINE_GB=%s\n' "$CACHE_GB" "$ENGINE_GB" >> /etc/ci-runner/host.env
  ok "prefix ci-1, label $LABEL; $CACHE_GB GB downloads + $ENGINE_GB GB engine per runner: $RUNNERS_MAX runners fill $(( per * RUNNERS_MAX )) GB of the $size_gb GB disk, leaving $(( size_gb - SYSTEM_GB - per * RUNNERS_MAX )) GB free"
else
  bad "the disk under $HOMEDIR is $size_gb GB: too small for $RUNNERS_MAX runners and $FREE_GB GB free (Ubuntu's installer makes the root LV about half the disk: lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv, then run this again)"
fi
chmod 644 /etc/ci-runner/host.env

step "linger: $U's user manager runs without a login"
loginctl enable-linger "$U"
for i in $(seq 20); do [ -S "/run/user/$UID_R/bus" ] && break; sleep 0.5; done
[ -S "/run/user/$UID_R/bus" ] && ok "user manager up" || bad "no user manager for $U"
# The slice's cgroup exists only once the user manager runs, so the cap's cpuset is checked here, not above
eff=$(cat "/sys/fs/cgroup/user.slice/user-$UID_R.slice/cpuset.cpus.effective" 2>/dev/null)
[ "$eff" = "$CPU_SET" ] && ok "cpuset.cpus.effective $eff" || bad "cpuset.cpus.effective is '$eff', not $CPU_SET"


# Never restart a runner that has a job (infra/x3/x3-ci-runner-setup.sh has the incident): a busy runner
# takes the new files on its own, in the fresh container it starts after the job; only idle runners are
# restarted here. A job is busy when a Runner.Worker runs under that instance's engine (its containerd-shim
# names the socket e-<instance>). A job a runner takes between the check and its restart is still lost.
busy_instances() {
  local w p a
  # Not pgrep -u gh-runner: jobs run as runner, uid 201000 (entrypoint.sh).
  for w in $(pgrep -f 'bin/Runner.Worker'); do
    p=$w
    while [ "${p:-1}" -gt 1 ]; do
      a=$(ps -o args= -p "$p")
      if [[ $a == *containerd-shim* ]]; then grep -oE "/run/user/$UID_R/e-[A-Za-z0-9_.-]+/" <<<"$a" | head -1 | sed -E 's#.*/e-##; s#/$##'; break; fi
      p=$(ps -o ppid= -p "$p" | tr -d ' ')
    done
  done
}
UC() { systemctl --user -M "$U@" "$@"; }
step "runner folder on XFS with reflink: $HOMEDIR/ci-runner, a loop image $RFS_IMG (${RFS_GB}G, sparse)"
# Common's python-env keeps a built venv in the cache and gives each job a reflink copy (seconds); without
# reflink it rebuilds (6 min, CPU the tests need). The X3's home is btrfs; ci-1's / is ext4 over the whole
# disk, so the cache and the work folders (both under ci-runner/, so a reflink between them works) go on an
# XFS image file. Moving onto it needs every runner idle: the runners and engines stop, the folder is copied
# in, and they start again.
RDIR="$HOMEDIR/ci-runner"
if [ "$(findmnt -n -o FSTYPE --target "$RDIR" 2>/dev/null)" = xfs ]; then
  ok "$RDIR is on XFS ($(findmnt -n -o SOURCE --target "$RDIR"))"
elif [ -n "$(busy_instances)" ]; then
  bad "runners have jobs ($(busy_instances | tr '\n' ' ')): run again when they are idle"
else
  units=$(UC list-units --all --plain --no-legend 'ci-runner@*' 'docker@*' 2>/dev/null | awk '$3=="active"{print $1}')
  [ -n "$units" ] && UC stop $units
  [ -f "$RFS_IMG" ] || { truncate -s "${RFS_GB}G" "$RFS_IMG" && mkfs.xfs -q -m reflink=1 "$RFS_IMG"; }
  install -d -m 755 -o "$U" -g "$U" "$RDIR"
  mv "$RDIR" "$RDIR.ext4" && install -d -m 755 -o "$U" -g "$U" "$RDIR" \
    && mount -o loop,noatime "$RFS_IMG" "$RDIR" && chown "$U:$U" "$RDIR" \
    && cp -a "$RDIR.ext4/." "$RDIR/" && rm -rf "$RDIR.ext4" \
    && ok "$RDIR moved onto $RFS_IMG" || bad "moving $RDIR onto $RFS_IMG failed; the old folder is $RDIR.ext4"
  [ -n "$units" ] && UC start $units
fi
# Mounted before gh-runner's user manager starts at boot, and it does not start without it
fst="$RFS_IMG $RDIR xfs loop,noatime,x-systemd.before=user@$UID_R.service,x-systemd.required-by=user@$UID_R.service 0 0"
grep -qF "$RFS_IMG $RDIR " /etc/fstab || { echo "$fst" >> /etc/fstab && systemctl daemon-reload; }
grep -qxF "$fst" /etc/fstab && ok "/etc/fstab mounts it at boot" || bad "/etc/fstab has another line for $RFS_IMG"
# Both ends inside $RDIR: a reflink never crosses filesystems
[ "$(findmnt -n -o FSTYPE --target "$RDIR")" = xfs ] && head -c 65536 /dev/urandom > "$RDIR/.rt-a" \
  && cp --reflink=always "$RDIR/.rt-a" "$RDIR/.rt-b" 2>/dev/null && ok "reflink works in $RDIR" || bad "no reflink in $RDIR"
rm -f "$RDIR/.rt-a" "$RDIR/.rt-b"

step "units and runner files in $HOMEDIR"
UD="$HOMEDIR/.config/systemd/user"
install -d -m 755 -o "$U" -g "$U" "$HOMEDIR/.config" "$HOMEDIR/.config/systemd" "$UD" "$UD/ci-runner@.service.d" "$HOMEDIR/ci-runner" "$HOMEDIR/ci-runner/image"
runner_changed=""
for f in docker@.service ci-runner@.service; do cmp -s "$CR/$f" "$UD/$f" || runner_changed=1; done
cmp -s "$CR/entrypoint.sh" "$HOMEDIR/ci-runner/entrypoint.sh" || runner_changed=1
cmp -s "$CR/Dockerfile" "$HOMEDIR/ci-runner/image/Dockerfile" || runner_changed=1
# CI_SLOTS_TOTAL is an Environment= line of ci-runner@.service (8 for the X3); a drop-in sets this box's, and
# survives sync.sh replacing the unit. sync.sh reads the drop-in too, for its ci_slots_total series.
slots_conf="$UD/ci-runner@.service.d/50-slots.conf"
printf '[Service]\nEnvironment=CI_SLOTS_TOTAL=%s\n' "$SLOTS" | cmp -s - "$slots_conf" || runner_changed=1
printf '[Service]\nEnvironment=CI_SLOTS_TOTAL=%s\n' "$SLOTS" | put 644 "$slots_conf" || bad "could not write $slots_conf"
install -m 644 -o "$U" -g "$U" "$CR/docker@.service" "$CR/ci-runner@.service" "$UD/"
# docker@.service sets PATH=/usr/local/bin:/usr/bin, enough on the X3 (Arch: /usr/sbin is /usr/bin); Ubuntu keeps
# sysctl, which dockerd-rootless.sh runs, in /usr/sbin (ci-1, 2026-12-21: "nsenter: failed to execute sysctl").
# A drop-in, like the slots, so the X3's unit and runners stay as they are.
path_conf="$UD/docker@.service.d/50-path.conf"
install -d -m 755 -o "$U" -g "$U" "$UD/docker@.service.d"
printf '[Service]\nEnvironment=PATH=/usr/local/bin:/usr/bin:/usr/sbin\n' | cmp -s - "$path_conf" || runner_changed=1
printf '[Service]\nEnvironment=PATH=/usr/local/bin:/usr/bin:/usr/sbin\n' | put 644 "$path_conf" || bad "could not write $path_conf"
install -m 755 -o "$U" -g "$U" "$CR/entrypoint.sh" "$HOMEDIR/ci-runner/entrypoint.sh"
install -m 644 -o "$U" -g "$U" "$CR/Dockerfile" "$HOMEDIR/ci-runner/image/Dockerfile"
ok "docker@.service (PATH with /usr/sbin), ci-runner@.service ($SLOTS job slots), entrypoint.sh, image/Dockerfile"

step "the sync: runner fixes without sudo (ci-runner/sync.sh, as $U every 2 minutes)"
OP=${SUDO_USER:-}
if [ -n "$OP" ] && [ "$OP" != root ]; then
  install -d -m 755 -o "$OP" -g "$OP" "$SRC_DIR"
  install -d -m 755 -o "$U" -g "$U" "$SRC_DIR"/log
  for f in docker@.service ci-runner@.service entrypoint.sh Dockerfile sync.sh; do install -m 644 -o "$OP" -g "$OP" "$CR/$f" "$SRC_DIR"/; done
  ok ""$SRC_DIR" (writable by $OP, read by $U), log in "$SRC_DIR"/log"
else
  bad "run through sudo from the operator's account, so "$SRC_DIR" gets its owner"
fi
install -m 755 -o "$U" -g "$U" "$CR/sync.sh" "$HOMEDIR/ci-runner/sync.sh"
install -m 644 -o "$U" -g "$U" "$CR/ci-runner-sync.service" "$CR/ci-runner-sync.timer" "$UD/"
ok "ci-runner-sync.service, ci-runner-sync.timer"
# The pool's own source and log folder (sync.sh reads CI_RUNNER_SRC): two pools never write one sync.log or ci-sizes.prom
install -d -m 755 -o "$U" -g "$U" "$UD/ci-runner-sync.service.d"
printf '[Service]\nEnvironment=CI_RUNNER_SRC=%s\n' "$SRC_DIR" | put 644 "$UD/ci-runner-sync.service.d/50-src.conf" && ok "sync reads $SRC_DIR" || bad "could not write the sync's source drop-in"

# AS <instance> <command…>: a command as gh-runner against that instance's engine.
AS() { local i=$1; shift; sudo -u "$U" env XDG_RUNTIME_DIR="/run/user/$UID_R" DOCKER_HOST="unix:///run/user/$UID_R/e-$i/docker.sock" "$@"; }
UC daemon-reload
UC enable --now ci-runner-sync.timer >/dev/null 2>&1 && ok "ci-runner-sync.timer enabled" || bad "ci-runner-sync.timer"

step "smoke: two engines side by side, each publishing port 15432, neither on ci-1"
smoke_ok=1
for i in smoke-a smoke-b; do
  UC start "docker@$i.service" >/dev/null 2>&1
  for _ in $(seq 40); do [ -S "/run/user/$UID_R/e-$i/docker.sock" ] && break; sleep 1; done
  if AS "$i" docker info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -q rootless \
     && AS "$i" docker run -d --name ci-smoke -p 15432:80 nginx:alpine >/dev/null 2>&1; then
    ok "engine $i up, a container publishing 15432"
  else
    bad "engine $i: no rootless engine or no container (journalctl _UID=$UID_R -n 30)"; smoke_ok=""
  fi
done
if [ -n "$smoke_ok" ]; then
  sleep 2
  for i in smoke-a smoke-b; do
    inside=$(AS "$i" docker run --rm --network host curlimages/curl -s -o /dev/null -w '%{http_code}' -m 8 http://127.0.0.1:15432/ 2>/dev/null)
    [ "$inside" = 200 ] && ok "engine $i: port reachable inside its own network (200)" || bad "engine $i: port not reachable inside ($inside)"
  done
  host=$(curl -s -o /dev/null -w '%{http_code}' -m 3 http://127.0.0.1:15432/ 2>/dev/null)
  [ "$host" != 200 ] && ok "port not on ci-1 itself (${host:-000})" || bad "port is published on ci-1"
fi
for i in smoke-a smoke-b; do
  AS "$i" docker rm -f ci-smoke >/dev/null 2>&1
  UC stop "docker@$i.service" >/dev/null 2>&1
  rm -rf "$HOMEDIR/.local/share/docker-$i"
done

if [ -n "$runner_changed" ]; then
  step "runners: restart the idle ones for their changed files; a busy one takes them after its job"
  busy=" $(busy_instances | tr '\n' ' ') "
  for u in $(UC list-units --all --plain --no-legend 'ci-runner@*' 2>/dev/null | awk '{print $1}'); do
    i=${u#ci-runner@}; i=${i%.service}
    if [[ $busy == *" $i "* ]]; then ok "$u has a job: it takes the change when the job ends"; continue; fi
    UC restart "$u" && ok "restarted $u (idle)" || bad "could not restart $u"
  done
fi

echo
[ "$fail" = 0 ] && echo "SETUP PASS — next: register a runner (infra/x3/ci-runner/register.sh <repo> <n> <token-file>)" || echo "SETUP FAIL — fix the FAIL lines and run again"
exit $fail
