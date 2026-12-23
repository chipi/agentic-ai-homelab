#!/usr/bin/env bash
# The X3's CI runners on passive standby (operator, 2026-12-23: all CI runs on ci-1; a standby runner
# must not hold the X3's memory or CPU). Run as root:  bash standby.sh off | on | status
#   off  stops and disables every runner, its rootless Docker engine and the sync timer; the runners stay
#        registered on GitHub and show offline. Refuses while any runner has a job.
#   on   starts them again; then add `linux-x64` back to the X3 runners (infra/optiplex/README.md) for jobs
#        to reach them.
# GitHub removes a self-hosted runner that has not connected for 14 days: after that, `on` needs
# register.sh for each runner first.
set -u
U=gh-runner
CR=/var/lib/gh-runner/ci-runner
LIST=/etc/ci-runner/x3-standby.list
UC() { systemctl --user -M "$U@" "$@"; }
[ "$(id -u)" = 0 ] || { echo "STANDBY FAIL: run as root"; exit 1; }

case "${1:-status}" in
off)
  mapfile -t ids < <(UC list-units 'ci-runner@*' --all --no-legend --plain | awk '{print $1}' | sed 's/^ci-runner@//; s/\.service$//')
  [ "${#ids[@]}" -gt 0 ] || { echo "STANDBY FAIL: no ci-runner@ units found"; exit 1; }
  for i in "${ids[@]}"; do
    if [ -e "$CR/work/$i/.job-running" ]; then echo "STANDBY FAIL: $i has a job; nothing stopped"; exit 1; fi
  done
  mkdir -p /etc/ci-runner && printf '%s\n' "${ids[@]}" > "$LIST"
  UC disable --now ci-runner-sync.timer >/dev/null 2>&1
  for i in "${ids[@]}"; do UC disable --now "ci-runner@$i.service" >/dev/null 2>&1; done
  for i in "${ids[@]}"; do UC disable --now "docker@$i.service" >/dev/null 2>&1; done
  echo "stopped ${#ids[@]} runners and their engines; list in $LIST"
  ;;
on)
  [ -s "$LIST" ] || { echo "STANDBY FAIL: no $LIST (was off run?)"; exit 1; }
  while read -r i; do UC enable --now "docker@$i.service" >/dev/null 2>&1; done < "$LIST"
  while read -r i; do UC enable --now "ci-runner@$i.service" >/dev/null 2>&1; done < "$LIST"
  UC enable --now ci-runner-sync.timer >/dev/null 2>&1
  echo "started $(wc -l < "$LIST") runners"
  ;;
status) ;;
*) echo "usage: standby.sh off | on | status"; exit 2 ;;
esac

a=$(UC list-units 'ci-runner@*' 'docker@*' --state=active --no-legend --plain | wc -l)
t=$(UC is-active ci-runner-sync.timer)
echo "active runner and engine units: $a; sync timer: $t"
if [ "${1:-status}" = off ]; then [ "$a" = 0 ] && echo "STANDBY OFF: PASS" || { echo "STANDBY OFF: FAIL"; exit 1; }; fi
if [ "${1:-status}" = on ]; then [ "$a" -gt 0 ] && [ "$t" = active ] && echo "STANDBY ON: PASS" || { echo "STANDBY ON: FAIL"; exit 1; }; fi
