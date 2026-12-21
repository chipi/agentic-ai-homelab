#!/usr/bin/env bash
# The OptiPlex boxes' host jobs (ci-1, svc-1), run every minute as root by optiplex-host.timer from the deploy
# checkout; the port of infra/x3/x3-host.sh. The box is the hostname, so one script serves both boxes, and every
# series carries box="<hostname>" with the X3's names (the x3_ prefix is historical; box tells the machines apart):
#   1. container inventory of the system engine, through the shared mini-metrics/ctr.py (container_uptime_seconds);
#   2. service_up{box,service} for the units that are not containers: the collector (alloy-optiplex), Tailscale,
#      the system Docker engine, and on a CI box the runners' sync timer; plus optiplex_host_last_push_timestamp;
#   3. storage errors in this boot's kernel log by kind (x3_storage_kernel_errors{kind=ext4|nvme|io}), a count
#      since boot, as on the X3;
#   4. on a box with runners (user gh-runner): the runners' cap from their user slice (x3_ci_cpu_*, x3_ci_memory_*),
#      each runner's disk from the sync's log/ci-sizes.prom, and the free space under /var/lib/gh-runner.
# Pushes to VictoriaMetrics over the tailnet, as Alloy does. Each part is best effort: one failing never stops the others.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VM="${OPTIPLEX_VM_IMPORT:-https://vm.tail6d0ed4.ts.net/api/v1/import/prometheus}"
BOX=$(hostname -s)

push() { local what=$1 code; code=$(curl -s -m8 -o /dev/null -w '%{http_code}' --data-binary @- "$VM") || true
  case "$code" in 2??) ;; *) echo "optiplex-host: $what push to $VM failed: HTTP ${code:-none}" >&2 ;; esac; }

# 1. containers on the system engine (the runners' rootless engines are measured by part 4)
ids=$(docker ps -aq 2>/dev/null)
if [ -n "$ids" ]; then
  # shellcheck disable=SC2086
  docker inspect $ids --format '{{.Name}}	{{.State.Status}}	{{.State.StartedAt}}	{{index .Config.Labels "com.docker.compose.project"}}	{{json .NetworkSettings.Ports}}	{{.State.ExitCode}}	{{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}' 2>/dev/null \
    | python3 "$HERE/../mini-metrics/ctr.py" "$BOX" | push containers
fi

# 2. the units
up() { systemctl is-active --quiet "$1" && echo 1 || echo 0; }
{
  printf 'service_up{box="%s",service="alloy-optiplex"} %s\n' "$BOX" "$(up alloy-optiplex)"
  printf 'service_up{box="%s",service="tailscaled"} %s\n' "$BOX" "$(up tailscaled)"
  printf 'service_up{box="%s",service="docker"} %s\n' "$BOX" "$(up docker)"
  if id gh-runner >/dev/null 2>&1; then
    s=0; systemctl --user -M gh-runner@ is-active --quiet ci-runner-sync.timer 2>/dev/null && s=1
    printf 'service_up{box="%s",service="ci-runner-sync"} %s\n' "$BOX" "$s"
  fi
  printf 'optiplex_host_last_push_timestamp{box="%s"} %s\n' "$BOX" "$(date +%s)"
} | push units

# 3. storage errors in this boot's kernel log (ext4 on LVM on NVMe here, not the X3's btrfs)
journalctl -k -b --no-pager -q \
  --grep 'EXT4-fs (error|warning \(device [^)]*\): ext4_.*error)|nvme[0-9n]*: .*(I/O error|timeout|resetting controller|Abort status|failed)|blk_update_request|I/O error, dev|Buffer I/O error' \
  2>/dev/null | awk -v box="$BOX" '
    /EXT4-fs/ { x++; next }
    /nvme[0-9n]*: / { n++; next }
    { i++ }
    END { printf "x3_storage_kernel_errors{box=\"%s\",kind=\"ext4\"} %d\nx3_storage_kernel_errors{box=\"%s\",kind=\"nvme\"} %d\nx3_storage_kernel_errors{box=\"%s\",kind=\"io\"} %d\n", box, x, box, n, box, i }' \
  | push storage

# 4. the CI runners: their cap, their disk, and the free space where they live (only where gh-runner exists)
CI_UID=$(id -u gh-runner 2>/dev/null) && CG="/sys/fs/cgroup/user.slice/user-$CI_UID.slice" && [ -r "$CG/cpu.stat" ] && {
  CPUS="$CG/cpuset.cpus.effective"; [ -r "$CPUS" ] || CPUS=/sys/fs/cgroup/cpuset.cpus.effective
  awk -v box="$BOX" '
    FILENAME ~ /cpu.stat$/      { s[$1] = $2 }
    FILENAME ~ /cpu.max$/       { q = ($1 == "max") ? 0 : $1 / $2 }
    FILENAME ~ /cpuset.cpus.effective$/ { n = split($1, r, ","); for (i = 1; i <= n; i++) { split(r[i], b, "-"); ac += (b[2] == "" ? 1 : b[2] - b[1] + 1) } }
    FILENAME ~ /memory.events$/ { e[$1] = $2 }
    FILENAME ~ /cpu.pressure$/    && $1 == "some" { split($5, t, "="); cps = t[2] }
    FILENAME ~ /memory.pressure$/ && $1 == "some" { split($5, t, "="); mps = t[2] }
    FILENAME ~ /memory.current$/ { mc = $1 }
    FILENAME ~ /memory.peak$/    { mp = $1 }
    FILENAME ~ /memory.max$/     { mm = ($1 == "max") ? 0 : $1 }
    FILENAME ~ /memory.high$/    { mh = ($1 == "max") ? 0 : $1 }
    END {
      L = "{box=\"" box "\"}"
      printf "x3_ci_cpu_usage_seconds_total%s %.3f\n", L, s["usage_usec"] / 1e6
      printf "x3_ci_cpu_periods_total%s %d\nx3_ci_cpu_throttled_periods_total%s %d\n", L, s["nr_periods"], L, s["nr_throttled"]
      printf "x3_ci_cpu_throttled_seconds_total%s %.3f\nx3_ci_cpu_quota_cores%s %g\n", L, s["throttled_usec"] / 1e6, L, q
      printf "x3_ci_cpu_allowed_cores%s %d\n", L, ac
      printf "x3_ci_cpu_pressure_seconds_total%s %.3f\nx3_ci_memory_pressure_seconds_total%s %.3f\n", L, cps / 1e6, L, mps / 1e6
      printf "x3_ci_memory_bytes%s %d\nx3_ci_memory_peak_bytes%s %d\nx3_ci_memory_max_bytes%s %d\nx3_ci_memory_high_bytes%s %d\n", L, mc, L, mp, L, mm, L, mh
      printf "x3_ci_memory_high_events_total%s %d\nx3_ci_memory_max_events_total%s %d\nx3_ci_oom_kills_total%s %d\n", L, e["high"], L, e["max"], L, e["oom_kill"]
    }' "$CG/cpu.stat" "$CG/cpu.max" "$CPUS" "$CG/memory.events" "$CG/cpu.pressure" "$CG/memory.pressure" "$CG/memory.current" "$CG/memory.peak" "$CG/memory.max" "$CG/memory.high" \
  | push ci-cap
  SIZES=/srv/ci-runner-src/log/ci-sizes.prom
  [ -r "$SIZES" ] && push ci-sizes < "$SIZES"
  df -B1 --output=avail,size /var/lib/gh-runner 2>/dev/null | awk -v box="$BOX" 'NR == 2 { printf "x3_ci_disk_free_bytes{box=\"%s\"} %d\nx3_ci_disk_size_bytes{box=\"%s\"} %d\n", box, $1, box, $2 }' | push ci-disk
}
exit 0
