#!/bin/bash
# The X3 — self-hosted GitHub Actions runners for the private repos (ADR-0015): a service user
# `gh-runner` outside the docker group, and per runner a container on its own rootless Docker engine.
# Everything gh-runner runs is capped together in its user slice (12 cores, 48 GB), so CI cannot
# starve the operator's sessions or Outpost (was robotics-lab). The system engine is never touched.
#
# Idempotent. Run as root from the deploy checkout:
#   sudo bash ~/deploy/agentic-ai-homelab/infra/x3/x3-ci-runner-setup.sh
# Then register a runner per repo with ci-runner/register.sh (it prints the next step).
#
# Undo: for each instance, systemctl --user -M gh-runner@ disable --now ci-runner@<instance>
#       docker@<instance>, and delete the runner in the repo's Settings → Actions → Runners; then
#       loginctl disable-linger gh-runner;
#       userdel -r gh-runner; remove /etc/systemd/system/user-<uid>.slice.d/50-ci-cap.conf,
#       /usr/local/bin/dockerd-rootless.sh and the gh-runner lines in /etc/subuid and /etc/subgid;
#       pacman -Rs rootlesskit slirp4netns.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; CR="$HERE/ci-runner"
U=gh-runner
HOMEDIR=/var/lib/gh-runner
SUBID_START=200000   # marko holds 100000-165535
ROOTLESS_SHA=904c9b9e35f6927c0a5e65afb4d35b6bc9eb1278c878044501281fc728c9be46   # moby docker-v29.7.2 contrib/dockerd-rootless.sh
CPU_QUOTA=2000%   # 20 of 32 CPUs (operator, 2026-11-28: on 12, 5-6 jobs had some task waiting for a CPU
                  # 62-71% of the time; 12 from 8 on 2026-11-27, when 8 throttled the runners ~2,200 s in a night)
CPU_SET=4-15,20-27   # the CPUs the slice may run on, as many as the quota: one thread of each of 12 physical
                  # cores (4-15) and the second thread of 8 of them (20-27), leaving 0-3, 16-19 and 28-31 to
                  # the host. Jobs then see 20 CPUs and size their worker pools to the quota, where with all
                  # 32 visible they burst past it and were throttled in 5-38% of periods at 1-7 cores of
                  # average use (operator, 2026-11-27; RFC-0011 item 25)
MEM_MAX=48G       # the slice peaked at 26.8 GiB of 32 under 3 player runners; 5 need more

[ "$(id -u)" -eq 0 ] || { echo "!! must run as root: sudo bash $0"; exit 1; }
fail=0
ok()   { echo "OK    $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
step() { echo "==    $*"; }

step "packages (Arch extra): rootlesskit slirp4netns"
pacman -S --needed --noconfirm rootlesskit slirp4netns >/dev/null && ok "rootlesskit $(pacman -Q rootlesskit | cut -d' ' -f2), slirp4netns $(pacman -Q slirp4netns | cut -d' ' -f2)" || bad "pacman"

step "dockerd-rootless.sh (Docker's own, at the installed engine's version, checksum-pinned)"
if [ "$(sha256sum "$CR/dockerd-rootless.sh" | cut -d' ' -f1)" = "$ROOTLESS_SHA" ]; then
  install -m 755 -o root -g root "$CR/dockerd-rootless.sh" /usr/local/bin/dockerd-rootless.sh && ok "/usr/local/bin/dockerd-rootless.sh"
else
  bad "dockerd-rootless.sh does not match its pinned checksum"
fi

step "user $U (no login shell, not in the docker group)"
id "$U" >/dev/null 2>&1 || useradd --system --create-home --home-dir "$HOMEDIR" --shell /usr/bin/nologin "$U"
UID_R=$(id -u "$U")
if id -nG "$U" | tr ' ' '\n' | grep -qx docker; then bad "$U is in the docker group"; else ok "$U uid $UID_R, groups: $(id -nG "$U")"; fi
for f in /etc/subuid /etc/subgid; do
  grep -q "^$U:" "$f" || echo "$U:$SUBID_START:65536" >> "$f"
done
ok "subordinate ids: $(grep "^$U:" /etc/subuid)"

step "the cap: everything $U runs shares $CPU_QUOTA CPU on CPUs $CPU_SET and $MEM_MAX memory"
d=/etc/systemd/system/user-$UID_R.slice.d
mkdir -p "$d"
printf '[Slice]\nCPUQuota=%s\nAllowedCPUs=%s\nMemoryMax=%s\nMemoryHigh=%s\n' "$CPU_QUOTA" "$CPU_SET" "$MEM_MAX" "$(( ${MEM_MAX%G} * 7 / 8 ))G" > "$d/50-ci-cap.conf"
systemctl daemon-reload
ok "$(systemctl show "user-$UID_R.slice" -p CPUQuotaPerSecUSec -p AllowedCPUs -p MemoryMax | tr '\n' ' ')"
eff=$(cat "/sys/fs/cgroup/user.slice/user-$UID_R.slice/cpuset.cpus.effective" 2>/dev/null)
[ "$eff" = "$CPU_SET" ] && ok "cpuset.cpus.effective $eff" || bad "cpuset.cpus.effective is '$eff', not $CPU_SET"

step "linger: $U's user manager runs without a login"
loginctl enable-linger "$U"
for i in $(seq 20); do [ -S "/run/user/$UID_R/bus" ] && break; sleep 0.5; done
[ -S "/run/user/$UID_R/bus" ] && ok "user manager up" || bad "no user manager for $U"


step "units and runner files in $HOMEDIR"
UD="$HOMEDIR/.config/systemd/user"
install -d -m 755 -o "$U" -g "$U" "$HOMEDIR/.config" "$HOMEDIR/.config/systemd" "$UD" "$HOMEDIR/ci-runner" "$HOMEDIR/ci-runner/image"
runner_changed=""
for f in docker@.service ci-runner@.service; do cmp -s "$CR/$f" "$UD/$f" || runner_changed=1; done
cmp -s "$CR/entrypoint.sh" "$HOMEDIR/ci-runner/entrypoint.sh" || runner_changed=1
cmp -s "$CR/Dockerfile" "$HOMEDIR/ci-runner/image/Dockerfile" || runner_changed=1
install -m 644 -o "$U" -g "$U" "$CR/docker@.service" "$CR/ci-runner@.service" "$UD/"
install -m 755 -o "$U" -g "$U" "$CR/entrypoint.sh" "$HOMEDIR/ci-runner/entrypoint.sh"
install -m 644 -o "$U" -g "$U" "$CR/Dockerfile" "$HOMEDIR/ci-runner/image/Dockerfile"
ok "docker@.service, ci-runner@.service, entrypoint.sh, image/Dockerfile"

step "the sync: runner fixes without sudo (ci-runner/sync.sh, as $U every 2 minutes)"
OP=${SUDO_USER:-}
if [ -n "$OP" ] && [ "$OP" != root ]; then
  install -d -m 755 -o "$OP" -g "$OP" /srv/ci-runner-src
  install -d -m 755 -o "$U" -g "$U" /srv/ci-runner-src/log
  for f in docker@.service ci-runner@.service entrypoint.sh Dockerfile sync.sh; do install -m 644 -o "$OP" -g "$OP" "$CR/$f" /srv/ci-runner-src/; done
  ok "/srv/ci-runner-src (writable by $OP, read by $U), log in /srv/ci-runner-src/log"
else
  bad "run through sudo from the operator's account, so /srv/ci-runner-src gets its owner"
fi
install -m 755 -o "$U" -g "$U" "$CR/sync.sh" "$HOMEDIR/ci-runner/sync.sh"
install -m 644 -o "$U" -g "$U" "$CR/ci-runner-sync.service" "$CR/ci-runner-sync.timer" "$UD/"
ok "ci-runner-sync.service, ci-runner-sync.timer"

UC() { systemctl --user -M "$U@" "$@"; }
# AS <instance> <command…>: a command as gh-runner against that instance's engine.
AS() { local i=$1; shift; sudo -u "$U" env XDG_RUNTIME_DIR="/run/user/$UID_R" DOCKER_HOST="unix:///run/user/$UID_R/e-$i/docker.sock" "$@"; }
UC daemon-reload
UC enable --now ci-runner-sync.timer >/dev/null 2>&1 && ok "ci-runner-sync.timer enabled" || bad "ci-runner-sync.timer"

# Until 2026-11-25 all runners shared one engine (docker.service); each now has its own.
if [ -f "$UD/docker.service" ]; then
  step "retire the shared engine of the first version"
  UC disable --now docker.service >/dev/null 2>&1
  rm -f "$UD/docker.service"; UC daemon-reload
  rm -rf "$HOMEDIR/.local/share/docker"
  ok "docker.service stopped and removed, with its images and volumes"
  echo "NOTE  runners registered on it lost their registration: register each again with register.sh"
fi

step "smoke: two engines side by side, each publishing port 15432, neither on the X3"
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
  [ "$host" != 200 ] && ok "port not on the X3 itself (${host:-000})" || bad "port is published on the X3"
fi
for i in smoke-a smoke-b; do
  AS "$i" docker rm -f ci-smoke >/dev/null 2>&1
  UC stop "docker@$i.service" >/dev/null 2>&1
  rm -rf "$HOMEDIR/.local/share/docker-$i"
done

# Never restart a runner that has a job: restarting all eight for one fix killed every job in flight
# (operator, 2026-11-26). A busy runner takes the new files on its own, in the fresh container it
# starts after the job (entrypoint.sh); only idle runners are restarted here. A job is busy when a
# Runner.Worker runs under that instance's engine (its containerd-shim names the socket e-<instance>).
# A job a runner takes in the moment between the check and its restart is still lost.
busy_instances() {
  local w p a
  # Not pgrep -u gh-runner: jobs run as runner, uid 201000 on the X3 (entrypoint.sh).
  for w in $(pgrep -f 'bin/Runner.Worker'); do
    p=$w
    while [ "${p:-1}" -gt 1 ]; do
      a=$(ps -o args= -p "$p")
      if [[ $a == *containerd-shim* ]]; then grep -oE "/run/user/$UID_R/e-[A-Za-z0-9_.-]+/" <<<"$a" | head -1 | sed -E 's#.*/e-##; s#/$##'; break; fi
      p=$(ps -o ppid= -p "$p" | tr -d ' ')
    done
  done
}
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
[ "$fail" = 0 ] && echo "SETUP PASS — next: register a runner (infra/x3/ci-runner/register.sh)" || echo "SETUP FAIL — fix the FAIL lines and run again"
exit $fail
