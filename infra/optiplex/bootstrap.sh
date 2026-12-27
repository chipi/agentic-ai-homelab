#!/bin/bash
# The two Dell OptiPlex Micro 7010 boxes (ci-1: the CI box of RFC-0011 B2; svc-1: services, which ones is
# for an ADR to decide): the base both share, on Ubuntu Server 26.04 LTS (24.04 also accepted) installed by the operator with
# OpenSSH and Tailscale. Packages, security-only unattended upgrades with no automatic reboot, UTC,
# an sshd that takes keys only (when it is safe), Docker Engine from Docker's apt repo, a size-capped
# journal, the deploy checkout, and Grafana Alloy as a system service.
#
# Idempotent. Run as root through sudo from the operator's account, with the box's name:
#   sudo bash bootstrap.sh ci-1      # or svc-1
# Then, on ci-1: sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/ci-runner-setup.sh
#
# Undo: systemctl disable --now optiplex-host.timer alloy-optiplex svc1-backup.timer evh-serve.timer (svc-1); rm /etc/sysctl.d/60-svc1-nonlocal-bind.conf /etc/docker/daemon.json (svc-1); rm /etc/systemd/system/optiplex-host.{service,timer}; rm /etc/systemd/system/alloy-optiplex.service
#       /etc/systemd/system/multi-user.target.wants/alloy-optiplex.service; rm -r /opt/alloy /opt/alloy-1.17.0
#       /var/lib/alloy-optiplex; rm /etc/ssh/sshd_config.d/00-homelab-hardening.conf and systemctl reload ssh;
#       rm /etc/systemd/journald.conf.d/50-homelab.conf /etc/apt/apt.conf.d/20auto-upgrades
#       /etc/apt/apt.conf.d/52homelab-unattended; apt-get purge docker-ce docker-ce-cli containerd.io
#       docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras uidmap, then rm
#       /etc/apt/sources.list.d/docker.sources /etc/apt/keyrings/docker.asc; rm -r /srv/deploy/agentic-ai-homelab.
#       The hostname, the timezone, the grown root volume and the operator's sudoers rule
#       (/etc/sudoers.d/90-<operator>-nopasswd) stay.
set -uo pipefail

BOX=${1:-}
ALLOY_V=1.17.0   # the fleet's version (infra/observability/hosts/x3/README.md)
DOCKER_FPR=9DC858229FC7DD38854AE2D88D81803C0EBFCD88   # Docker's package-signing key, as published at docs.docker.com
REPO_URL=https://github.com/chipi/agentic-ai-homelab.git
DEPLOY=/srv/deploy/agentic-ai-homelab

[ "$(id -u)" -eq 0 ] || { echo "!! must run as root: sudo bash $0 <ci-1|svc-1>"; exit 1; }
case "$BOX" in ci-1|svc-1) ;; *) echo "!! usage: sudo bash $0 <ci-1|svc-1>"; exit 1 ;; esac
# shellcheck disable=SC1091
. /etc/os-release   # sets NAME, VERSION_ID…: the box name is BOX, never NAME (os-release overwrote it, 2026-12-21)
{ [ "${ID:-}" = ubuntu ] && case "${VERSION_ID:-}" in 24.04|26.04) true ;; *) false ;; esac; } || { echo "!! Ubuntu 26.04 or 24.04 only (this is ${PRETTY_NAME:-unknown})"; exit 1; }
OP=${SUDO_USER:-}
{ [ -n "$OP" ] && [ "$OP" != root ]; } || { echo "!! run through sudo from the operator's account, so the deploy checkout and the ssh check know whose they are"; exit 1; }

fail=0
ok()   { echo "OK    $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
step() { echo "==    $*"; }
# quiet <cmd…>: no output on success, the last lines on failure
quiet() { local out; out=$("$@" 2>&1) || { echo "$out" | tail -15; return 1; }; }

export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a

# The whole script is one function: the deploy checkout below can be the very file bash is reading, and a
# pull rewrites it; bash has parsed the function in full before it runs.
main() {
step "hostname $BOX"
if [ "$(hostnamectl --static)" != "$BOX" ]; then
  hostnamectl set-hostname "$BOX" || bad "hostnamectl"
fi
# hostnamectl leaves /etc/hosts alone; without the line sudo warns "unable to resolve host"
if grep -q '^127\.0\.1\.1' /etc/hosts; then sed -i -E "s/^127\.0\.1\.1.*/127.0.1.1 $BOX/" /etc/hosts; else echo "127.0.1.1 $BOX" >> /etc/hosts; fi
[ "$(hostnamectl --static)" = "$BOX" ] && ok "hostname $(hostnamectl --static)" || bad "hostname is $(hostnamectl --static), not $BOX"

step "apt update and upgrade"
quiet apt-get update -qq && quiet apt-get -y -qq -o Dpkg::Options::=--force-confold upgrade && ok "upgraded" || bad "apt update/upgrade"

step "base packages: git curl jq unzip htop ca-certificates gnupg unattended-upgrades"
quiet apt-get install -y -qq git curl jq unzip htop ca-certificates gnupg unattended-upgrades && ok "installed" || bad "apt install"

step "sudo without a password for $OP (operator, 2026-12-21: agents run root steps over SSH; the SSH key is the gate)"
# sshd takes keys only (below), so the key that reaches $OP is the one gate to root. The operator writes this file
# by hand at the console before the first run (README step 4); here it is kept as versioned.
SUDOERS=/etc/sudoers.d/90-$OP-nopasswd
printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$OP" > "$SUDOERS.new"
if visudo -cqf "$SUDOERS.new"; then
  chmod 440 "$SUDOERS.new" && mv "$SUDOERS.new" "$SUDOERS" && ok "$SUDOERS"
else
  rm -f "$SUDOERS.new"; bad "visudo rejected the rule for $OP"
fi

step "root filesystem: the whole disk (Ubuntu's installer gives the LVM root volume 100 GB and leaves the rest free)"
ROOTDEV=$(findmnt -no SOURCE /)
if lvs "$ROOTDEV" >/dev/null 2>&1; then
  VG=$(lvs --noheadings -o vg_name "$ROOTDEV" | tr -d ' ')
  VG_FREE=$(vgs --noheadings -o vg_free_count "$VG" | tr -d ' ')
  if [ "${VG_FREE:-0}" -gt 0 ]; then
    quiet lvextend -r -l +100%FREE "$ROOTDEV" && ok "grew $ROOTDEV by $VG_FREE extents: $(df -h --output=size / | tail -1 | tr -d ' ')" || bad "lvextend -r -l +100%FREE $ROOTDEV"
  else
    ok "$ROOTDEV fills $VG: $(df -h --output=size / | tail -1 | tr -d ' ')"
  fi
else
  ok "/ is not on LVM ($ROOTDEV): $(df -h --output=size / | tail -1 | tr -d ' ')"
fi

step "Tailscale up (installed and logged in by the operator, README step 5)"
if [ "$(tailscale status --json 2>/dev/null | jq -r .BackendState)" = Running ]; then
  ok "on the tailnet as $(tailscale status --json | jq -r '.Self.DNSName' | cut -d. -f1), $(tailscale ip -4 | head -1)"
else
  bad "Tailscale is not running or not logged in: curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up"
fi

step "unattended upgrades: security pocket only, no automatic reboot"
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
printf 'Unattended-Upgrade::Automatic-Reboot "false";\n' > /etc/apt/apt.conf.d/52homelab-unattended
# Ubuntu's own origins list has -updates commented out; a later edit that enables it must not go unseen
if apt-config dump | grep -E '^Unattended-Upgrade::Allowed-Origins' | grep -q -- '-updates'; then
  bad "unattended-upgrades also takes the -updates pocket (apt-config dump | grep Allowed-Origins)"
else
  ok "security pocket only, automatic reboot off"
fi

step "timezone UTC"
timedatectl set-timezone UTC && ok "$(timedatectl show -p Timezone --value)" || bad "timedatectl"

step "sshd: keys only, no root login (only when $OP already has a key)"
OPHOME=$(getent passwd "$OP" | cut -d: -f6)
if [ -s "$OPHOME/.ssh/authorized_keys" ]; then
  install -d -m 755 /etc/ssh/sshd_config.d
  # 00-: sshd takes the first value it reads, and cloud-init's 50-cloud-init.conf may say PasswordAuthentication yes
  printf 'PasswordAuthentication no\nPermitRootLogin no\n' > /etc/ssh/sshd_config.d/00-homelab-hardening.conf
  if sshd -t 2>/dev/null; then
    systemctl reload ssh 2>/dev/null || true
    if [ "$(sshd -T | awk '$1 == "passwordauthentication" { print $2 }')" = no ] && [ "$(sshd -T | awk '$1 == "permitrootlogin" { print $2 }')" = no ]; then
      ok "sshd -T: passwordauthentication no, permitrootlogin no"
    else
      bad "sshd -T does not show the hardening (another drop-in wins? sshd -T | grep -iE 'passwordauth|permitroot')"
    fi
  else
    rm -f /etc/ssh/sshd_config.d/00-homelab-hardening.conf
    bad "sshd -t rejected the drop-in; removed it"
  fi
else
  bad "$OPHOME/.ssh/authorized_keys is missing or empty: not hardening sshd, or $OP would be locked out. Add a key (ssh-copy-id, or ssh-import-id-gh chipi), then run this again"
fi

step "Docker Engine from Docker's apt repo"
install -m 0755 -d /etc/apt/keyrings
quiet curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc && chmod a+r /etc/apt/keyrings/docker.asc
fpr=$(gpg --show-keys --with-colons /etc/apt/keyrings/docker.asc 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
if [ "$fpr" = "$DOCKER_FPR" ]; then
  ok "key fingerprint $fpr"
  printf 'Types: deb\nURIs: https://download.docker.com/linux/ubuntu\nSuites: %s\nComponents: stable\nArchitectures: %s\nSigned-By: /etc/apt/keyrings/docker.asc\n' \
    "$VERSION_CODENAME" "$(dpkg --print-architecture)" > /etc/apt/sources.list.d/docker.sources
  quiet apt-get update -qq && quiet apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin docker-ce-rootless-extras uidmap \
    && ok "$(docker --version), $(docker compose version | head -1), rootlesskit $(rootlesskit --version 2>/dev/null | head -1)" || bad "apt install docker-ce"
else
  bad "Docker's key fingerprint is '${fpr:-none}', not $DOCKER_FPR: the repo is not added"
fi

if [ "$BOX" = svc-1 ]; then
  step "Docker daemon settings (svc-1): live-restore, and a wider address pool"
  # Docker's default pools (172.17-31 as /16s, 192.168 as /20s) were spent by 35 networks on 2026-12-26: "all predefined
  # address pools have been fully subnetted", and no new compose project could start. New networks take /24s from
  # 10.230.128.0/17 (128 of them); 10.230.0-127 stay for the stacks that pin a subnet (glitchtip, langfuse, umami, litellm,
  # backend), and stage-guard already covers 10.230.0.0/16. live-restore keeps containers running across a dockerd restart.
  # A pool change needs a restart (systemctl restart docker); live-restore is read on reload.
  DJ=$DEPLOY/infra/optiplex/docker/daemon.svc-1.json
  if [ -f "$DJ" ] && ! cmp -s "$DJ" /etc/docker/daemon.json; then
    install -d /etc/docker && install -m 644 "$DJ" /etc/docker/daemon.json && systemctl reload docker \
      && ok "/etc/docker/daemon.json written and reloaded; restart docker for the pool (containers stay up)" || bad "daemon.json"
  else
    ok "/etc/docker/daemon.json up to date"
  fi
fi

step "journald: persistent, capped at 1G"
install -d /etc/systemd/journald.conf.d
printf '[Journal]\nStorage=persistent\nSystemMaxUse=1G\n' > /etc/systemd/journald.conf.d/50-homelab.conf
systemctl restart systemd-journald && ok "$(journalctl --disk-usage)" || bad "systemd-journald restart"

step "deploy checkout $DEPLOY (owned by $OP)"
install -d -m 755 -o "$OP" -g "$OP" /srv/deploy
if [ -d "$DEPLOY/.git" ]; then
  sudo -u "$OP" git -C "$DEPLOY" pull -q --ff-only && ok "pulled to $(git -C "$DEPLOY" rev-parse --short HEAD) on $(git -C "$DEPLOY" branch --show-current)" \
    || bad "git pull --ff-only in $DEPLOY (local changes, or a branch that diverged)"
else
  sudo -u "$OP" git clone -q "$REPO_URL" "$DEPLOY" && ok "cloned at $(git -C "$DEPLOY" rev-parse --short HEAD)" || bad "git clone $REPO_URL"
fi

step "Grafana Alloy v$ALLOY_V as a system service (config from the deploy checkout)"
A=/opt/alloy-$ALLOY_V
if [ "$("$A/alloy" --version 2>/dev/null | awk 'NR == 1 { print $3 }')" != "v$ALLOY_V" ]; then
  tmp=$(mktemp -d)
  base=https://github.com/grafana/alloy/releases/download/v$ALLOY_V
  if quiet curl -fsSL -o "$tmp/alloy-linux-amd64.zip" "$base/alloy-linux-amd64.zip" && quiet curl -fsSL -o "$tmp/SHA256SUMS" "$base/SHA256SUMS" \
     && (cd "$tmp" && grep ' alloy-linux-amd64\.zip$' SHA256SUMS | sha256sum -c --status); then
    install -d "$A" && unzip -qo "$tmp/alloy-linux-amd64.zip" -d "$tmp" && install -m 755 "$tmp/alloy-linux-amd64" "$A/alloy" && ok "alloy $ALLOY_V, SHA256SUMS-verified" || bad "unpacking alloy"
  else
    bad "alloy download or its SHA256SUMS check"
  fi
  rm -rf "$tmp"
else
  ok "alloy $ALLOY_V already in $A"
fi
ln -sfn "$A" /opt/alloy
UNIT=$DEPLOY/infra/observability/hosts/optiplex/alloy-optiplex.service
if [ -x "$A/alloy" ] && [ -f "$UNIT" ]; then
  systemctl link "$UNIT" >/dev/null 2>&1 || true
  systemctl daemon-reload
  systemctl enable alloy-optiplex >/dev/null 2>&1 && systemctl restart alloy-optiplex
  sleep 3
  if systemctl is-active -q alloy-optiplex && curl -fs -m 5 http://127.0.0.1:12346/-/ready >/dev/null; then
    ok "alloy-optiplex active, instance label $BOX, ready on 127.0.0.1:12346"
  else
    bad "alloy-optiplex not ready: journalctl -u alloy-optiplex -n 30"
  fi
else
  bad "no alloy binary or no unit file in the deploy checkout: alloy-optiplex not started"
fi

step "host jobs: optiplex-host.timer every minute (containers, unit health, storage errors, CI runners -> the mini)"
HU=$DEPLOY/infra/optiplex
if [ -f "$HU/optiplex-host.service" ] && [ -f "$HU/optiplex-host.timer" ]; then
  systemctl link "$HU/optiplex-host.service" "$HU/optiplex-host.timer" >/dev/null 2>&1 || true
  systemctl daemon-reload
  if systemctl enable --now optiplex-host.timer >/dev/null 2>&1 && systemctl start optiplex-host.service && [ "$(systemctl show -p Result --value optiplex-host.service)" = success ]; then
    ok "optiplex-host.timer enabled; one run: success"
  else
    bad "optiplex-host: journalctl -u optiplex-host -n 20"
  fi
else
  bad "no optiplex-host unit in the deploy checkout"
fi

if [ "$BOX" = svc-1 ]; then
  step "non-local bind: services publish on svc-1's tailnet address (ADR-0016), which can appear after Docker at boot"
  echo 'net.ipv4.ip_nonlocal_bind = 1' > /etc/sysctl.d/60-svc1-nonlocal-bind.conf
  if sysctl -q -p /etc/sysctl.d/60-svc1-nonlocal-bind.conf && [ "$(sysctl -n net.ipv4.ip_nonlocal_bind)" = 1 ]; then ok "net.ipv4.ip_nonlocal_bind = 1"
  else bad "net.ipv4.ip_nonlocal_bind"; fi
fi

if [ "$BOX" = svc-1 ]; then
  step "nightly backup: svc1-backup.timer at 04:30 UTC (restic to the Storage Box, ADR-0014)"
  if [ -r /home/marko/.config/homelab-backup/restic.env ]; then
    systemctl link "$HU/svc1-backup.service" "$HU/svc1-backup.timer" >/dev/null 2>&1 || true
    systemctl daemon-reload
    if systemctl enable --now svc1-backup.timer >/dev/null 2>&1; then ok "svc1-backup.timer enabled, next: $(systemctl show -p NextElapseUSecRealtime --value svc1-backup.timer)"
    else bad "svc1-backup.timer: systemctl status svc1-backup.timer"; fi
  else
    bad "no /home/marko/.config/homelab-backup/restic.env (ADR-0014's per-host repository; see infra/backup/README.md)"
  fi
fi

if [ "$BOX" = svc-1 ]; then
  step "eval catalogs: evh-serve.timer every 5 minutes (infra/evh-serve, ADR-0016 wave 1)"
  E=$DEPLOY/infra/evh-serve
  if ls /home/marko/.config/evh-serve/*_deploy_key >/dev/null 2>&1; then
    systemctl link "$E/evh-serve.service" "$E/evh-serve.timer" >/dev/null 2>&1 || true
    systemctl daemon-reload
    if systemctl enable --now evh-serve.timer >/dev/null 2>&1; then ok "evh-serve.timer enabled, next: $(systemctl show -p NextElapseUSecRealtime --value evh-serve.timer)"
    else bad "evh-serve.timer: systemctl status evh-serve.timer"; fi
  else
    bad "no deploy keys in /home/marko/.config/evh-serve (infra/evh-serve/README.md)"
  fi
fi

[ -e /var/run/reboot-required ] && echo "NOTE  a reboot is pending (the kernel or libc changed); unattended upgrades never reboot: do it when the box is idle"

echo
if [ "$fail" = 0 ]; then
  echo "BOOTSTRAP PASS — $BOX"
  [ "$BOX" = ci-1 ] && echo "next: sudo bash $DEPLOY/infra/optiplex/ci-runner-setup.sh"
else
  echo "BOOTSTRAP FAIL — fix the FAIL lines and run again"
fi
exit "$fail"
}

main
exit $?
