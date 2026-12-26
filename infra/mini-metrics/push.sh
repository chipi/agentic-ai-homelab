#!/bin/bash
# Mini host metrics -> VictoriaMetrics. Everything carries instance=homelab so the
# box is queryable by one label (matching node_exporter + prod/dgx). Sources:
# custom mini_* summaries (CPU/mem/disk/IO/load, macOS-specific — darwin
# node_exporter omits mem + disk IO) + service_up health + docker stats. Custom
# metrics also keep host=mini for back-compat. node_* is NOT pushed from here:
# alloy-homelab scrapes the same :9100 (observability/hosts/homelab/config.alloy);
# pushing it here too doubled every node_* series (2026-10-15).
VM=http://localhost:8428/api/v1/import/prometheus
D=/usr/local/bin/docker
PAGE=$(sysctl -n hw.pagesize); TOTAL=$(sysctl -n hw.memsize)
SVCS="grafana:3000:/api/health glitchtip:8090:/_health/ langfuse:4000:/api/public/health umami:3001:/api/heartbeat litellm:4001:/health/liveliness victoriametrics:8428:/health victorialogs:9428:/health victoriatraces:10428:/health"
# CPU-temp reader (osx-cpu-temp, GPL — GPL so not vendored into this MIT repo).
# SELF-PROVISIONING: build it once, next to this script, if missing — so a fresh
# machine reinstall gets CPU temp with no manual step (needs Xcode CLT git+make +
# one network fetch; silently skips if unavailable). This is the reproducibility
# story for the tool — the collector installs its own dependency on first run.
TBIN="$(cd "$(dirname "$0")" && pwd)/osx-cpu-temp"
if [ ! -x "$TBIN" ] && command -v git >/dev/null 2>&1 && command -v make >/dev/null 2>&1; then
  _t=$(mktemp -d) && git clone --depth 1 -q https://github.com/lavoiesl/osx-cpu-temp "$_t" 2>/dev/null \
    && make -C "$_t" >/dev/null 2>&1 && cp "$_t/osx-cpu-temp" "$TBIN" && chmod +x "$TBIN"; rm -rf "$_t"
fi
# Alert-rule drift (infra/observability/rules-drift): does Grafana run the rules
# rules.yaml says? A committed rule is live only after a provisioning reload; on
# 2026-09-30 two committed changes had silently never loaded for 12 days (#58). Every
# 45th loop (~15 min). Non-fatal: a failed check pushes check_ok=0 and the loop goes on.
HOMELAB="$(cd "$(dirname "$0")/../.." && pwd)"
DRIFT_EVERY=45
CPU_EVERY=3
ENGINE_EVERY=180
loop=0
while true; do
  loop=$((loop + 1))
  if [ $(( (loop - 1) % DRIFT_EVERY )) -eq 0 ]; then
    # Compare live Grafana with rules.yaml on origin/main, not this checkout: nothing pulls the checkout, so a
    # commit it hadn't seen read as drift (2026-12-25, 15 rules). No fetch, no check (check_ok=0), never the stale file.
    RULES_MAIN="$HOME/.cache/rules-drift/rules.yaml"
    mkdir -p "$(dirname "$RULES_MAIN")"
    if git -C "$HOMELAB" fetch -q origin main 2>/dev/null \
       && git -C "$HOMELAB" show origin/main:infra/observability/backend/grafana/provisioning/alerting/rules.yaml > "$RULES_MAIN.tmp"; then
      mv "$RULES_MAIN.tmp" "$RULES_MAIN"
    else
      rm -f "$RULES_MAIN.tmp" "$RULES_MAIN"
    fi
    /usr/bin/python3 "$HOMELAB/infra/observability/rules-drift/drift.py" \
      --repo "$RULES_MAIN" \
      --grafana http://localhost:3000 --env "$HOMELAB/infra/observability/backend/.env" \
      --push "$VM" >/dev/null 2>&1 || true
  fi
  IDLE=$(top -l2 -n0 | grep "CPU usage" | tail -1 | sed "s/.*, \([0-9.]*\)% idle.*/\1/")
  CPU=$(echo "100 - ${IDLE:-100}" | bc -l 2>/dev/null)
  read AW CW WW < <(vm_stat | awk '/Pages active/{a=$3}/Pages wired/{w=$4}/Pages occupied by compressor/{c=$5}END{gsub("[.]","",a);gsub("[.]","",w);gsub("[.]","",c);print a,c,w}')
  USED_B=$(( (${AW:-0}+${CW:-0}+${WW:-0})*PAGE )); MEMPCT=$(echo "scale=2;$USED_B*100/$TOTAL"|bc -l)
  read AVAIL CAP < <(df -k / | tail -1 | awk '{print $4,$5}'); FREE_B=$(( ${AVAIL:-0}*1024 )); DPCT=${CAP%\%}
  read L1 L5 L15 < <(sysctl -n vm.loadavg | awk '{print $2,$3,$4}')
  SWAP_MB=$(sysctl -n vm.swapusage | sed 's/.*used = \([0-9.]*\)M.*/\1/'); SWAP_B=$(echo "${SWAP_MB:-0}*1048576/1"|bc)
  BOOT=$(sysctl -n kern.boottime | sed 's/.*{ sec = \([0-9]*\).*/\1/'); UP=$(( $(date +%s) - ${BOOT:-0} ))
  # Disk IO (macOS has no node_disk_* — darwin node_exporter omits it). iostat's
  # 1s sample: $2=transfers/s, $3=MB/s total (read+write; macOS doesn't split).
  read IOTPS IOMBPS < <(iostat -d -w1 -c2 disk0 2>/dev/null | tail -1 | awk '{print $2,$3}'); IOBPS=$(echo "${IOMBPS:-0}*1048576/1"|bc 2>/dev/null)
  # CPU temp via the self-provisioned osx-cpu-temp (TBIN set + built above);
  # silent if the build wasn't possible.
  TEMP=$([ -x "$TBIN" ] && "$TBIN" 2>/dev/null | awk '{print $1}')
  RUN=$($D ps -q 2>/dev/null | wc -l | tr -d " "); TOT=$($D ps -aq 2>/dev/null | wc -l | tr -d " ")
  RST=$($D ps --filter status=restarting -q 2>/dev/null | wc -l | tr -d " ")
  UNH=$($D ps --filter health=unhealthy -q 2>/dev/null | wc -l | tr -d " ")
  # Compose apps: running/total containers per compose project (the production
  # load) — so the page can show "which apps are up", not just a count.
  # total EXCLUDES cleanly-exited one-shots (Exited (0) — migrate/init jobs), so a
  # healthy app with a done init container reads all-green not amber. If nothing is
  # running, fall back to the raw count so a fully-stopped project still shows red.
  COMPOSE=$($D ps -a --format '{{.Label "com.docker.compose.project"}}|{{.State}}|{{.Status}}' 2>/dev/null \
    | awk -F'|' '$1!=""{a[$1]++; if($2=="running")r[$1]++; else if($3 ~ /^Exited \(0\)/)e0[$1]++}
        END{for(p in a){run=r[p]+0; tot=a[p]-(e0[p]+0); if(run==0)tot=a[p]; printf "%s %d %d\n",p,run,tot}}')
  # VM outbound health. The VM's network is lima's `limactl usernet` (gvisor-tap-vsock
  # v0.8.9), whose TCP forwarder admits only 10 half-open outbound connections and dials
  # without a timeout: one container retrying ~10 unreachable hosts blocks every new
  # outbound connection from the engine (2026-10-28: home-assistant polling devices at
  # their old addresses, ~15 min of no egress for delivery/LiteLLM/Alloy). Fixed upstream
  # in gvisor-tap-vsock 0.9.0, not yet in a lima release: agentic-ai-homelab#118.
  # SYN_SENT is counted every loop; the in-guest connect probe every 3rd loop (~1 min).
  UPID=$(pgrep -f 'limactl usernet' | head -1)
  SYN=""; [ -n "$UPID" ] && SYN=$(sudo -n lsof -nP -a -p "$UPID" -iTCP -sTCP:SYN_SENT 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')
  EGRESS=""
  if [ $(( loop % 3 )) -eq 1 ]; then
    EGRESS=$(sudo -n -u _dockerhost env HOME=/var/_dockerhost PATH=/usr/local/bin:$PATH \
      colima ssh -- sh -c 'for t in internet:1.1.1.1:443 lan:192.168.0.1:443; do n=${t%%:*}; r=${t#*:}; timeout 4 bash -c "</dev/tcp/${r%:*}/${r#*:}" 2>/dev/null && echo "$n 1" || echo "$n 0"; done' \
      </dev/null 2>/dev/null | grep -E '^(internet|lan) [01]$')
  fi
  {
    [ -n "$SYN" ] && printf 'mini_vm_usernet_syn_sent %s\n' "$SYN"
    [ -n "$EGRESS" ] && echo "$EGRESS" | while read -r tgt ok; do printf 'mini_vm_egress_ok{target="%s"} %s\n' "$tgt" "$ok"; done
    printf 'mini_cpu_used_percent %s\nmini_mem_used_percent %s\nmini_mem_used_bytes %s\nmini_mem_total_bytes %s\nmini_disk_free_bytes %s\nmini_disk_used_percent %s\nmini_disk_io_bytes_per_sec %s\nmini_disk_tps %s\nmini_load1 %s\nmini_load5 %s\nmini_load15 %s\nmini_swap_used_bytes %s\nmini_uptime_seconds %s\n' \
      "$CPU" "$MEMPCT" "$USED_B" "$TOTAL" "$FREE_B" "$DPCT" "${IOBPS:-0}" "${IOTPS:-0}" "$L1" "$L5" "$L15" "$SWAP_B" "$UP"
    [ -n "$TEMP" ] && printf 'mini_cpu_temp_celsius %s\n' "$TEMP"
    printf 'mini_docker_running %s\nmini_docker_total %s\nmini_docker_restarting %s\nmini_docker_unhealthy %s\n' "$RUN" "$TOT" "$RST" "$UNH"
    echo "$COMPOSE" | while read -r app run tot; do
      [ -z "$app" ] && continue
      up=0; [ "${run:-0}" = "${tot:-0}" ] && [ "${tot:-0}" -gt 0 ] && up=1
      printf 'compose_app_up{app="%s",box="mini"} %s\ncompose_app_running{app="%s",box="mini"} %s\ncompose_app_total{app="%s",box="mini"} %s\n' \
        "$app" "$up" "$app" "${run:-0}" "$app" "${tot:-0}"
    done
    for s in $SVCS; do
      n=${s%%:*}; r=${s#*:}; port=${r%%:*}; path=${r#*:}
      code=$(curl -s -o /dev/null -m3 -w "%{http_code}" "http://localhost:$port$path")
      up=0; [ "$code" = "200" ] && up=1; printf 'service_up{service="%s"} %s\n' "$n" "$up"
    done
    # `docker stats` prints a literal `--` for a container that has no sample yet (starting,
    # restarting, or exited mid-scrape). `${cpuv:-0}` does NOT catch that: `:-` substitutes only
    # when the value is empty or unset, and `--` is neither. So `--` went straight into the
    # payload and VictoriaMetrics rejected the line, logging an error for each one:
    #
    #   mini_container_cpu_percent{name="--"} --
    #     -> cannot parse value "--": unparsed tail left after parsing float64
    #
    # 49,151 of those in 24h (2026-09-17) — ~34/min, and the single largest source of error-level
    # logs anywhere in the estate by two orders of magnitude. Validate the SHAPE instead: anything
    # that is not a bare number is dropped to 0, and a row with no usable name is skipped
    # entirely rather than emitted as `name="--"`.
    $D stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}' 2>/dev/null | while IFS='|' read -r name cpu mem; do
      case "$name" in ''|--) continue ;; esac
      cpuv=${cpu%\%}; memu=${mem%% *}
      case "$cpuv" in ''|*[!0-9.]*) cpuv=0 ;; esac
      memb=$(echo "$memu" | awk '{v=$0;gsub(/[A-Za-z]/,"",v);u=$0;gsub(/[0-9.]/,"",u);m=(u=="GiB"?1073741824:(u=="MiB"?1048576:(u=="KiB"?1024:1)));printf "%d",v*m}')
      case "$memb" in ''|*[!0-9]*) memb=0 ;; esac
      printf 'mini_container_mem_bytes{name="%s"} %s\n' "$name" "$memb"
    done
  } | curl -s -o /dev/null --data-binary @- "$VM?extra_label=instance=homelab&extra_label=host=mini"
  # Container CPU as the kernel counts it: the cgroup's cumulative usage from the Docker API's
  # one-shot stats (cpu_stats.cpu_usage.total_usage, ns), pushed as a counter for rate(). It
  # replaces `docker stats`' CPU %, which read up to ~2x the cgroup's own usage here (2026-11-06:
  # ClickHouse 95% under a 0.5-core cap; the summed containers exceeded the host). Anchored on
  # cpu_stats: in one-shot mode precpu_stats is 0. Every 3rd loop (~1 min): a counter loses
  # nothing at a slower cadence, and it halves the requests through colima's socket forward.
  if [ $(( (loop - 1) % CPU_EVERY )) -eq 0 ]; then
    SOCK=$($D context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null); SOCK=${SOCK#unix://}
    for name in $($D ps --format '{{.Names}}' 2>/dev/null); do
      ns=$(curl -s -m3 --unix-socket "$SOCK" "http://localhost/containers/$name/stats?stream=false&one-shot=true" 2>/dev/null \
        | grep -o '"cpu_stats":{"cpu_usage":{"total_usage":[0-9]*' | head -1 | sed 's/.*://')
      case "$ns" in ''|*[!0-9]*) continue ;; esac
      awk -v n="$name" -v ns="$ns" 'BEGIN { printf "mini_container_cpu_seconds_total{name=\"%s\"} %.3f\n", n, ns / 1e9 }'
    done | curl -s -m8 -o /dev/null --data-binary @- "$VM?extra_label=instance=homelab&extra_label=host=mini" || true
  fi
  # per-container detail (name/state/uptime/port) for the landing page's Containers
  # table — via ctr.py (shared with dgx-scrape). Carries its own box label.
  CFMT=$(printf '{{.Name}}\t{{.State.Status}}\t{{.State.StartedAt}}\t{{index .Config.Labels "com.docker.compose.project"}}\t{{json .NetworkSettings.Ports}}\t{{.State.ExitCode}}\t{{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}')
  $D inspect $($D ps -aq) --format "$CFMT" 2>/dev/null \
    | python3 "$(cd "$(dirname "$0")" && pwd)/ctr.py" mini \
    | curl -s -m8 -o /dev/null --data-binary @- "$VM" || true
  # Each engine's disk by type, about hourly (every 180th loop), for the Hub's Docker disk table: the
  # production engine (read-only `system df`), and the dev engine when it runs (ADR-0009; the operator
  # starts it, so it is often down). The weekly docker-prune (infra/docker-maintenance) keeps the first small.
  if [ $(( loop % ENGINE_EVERY )) -eq 1 ]; then
    { $D system df --format '{{json .}}' 2>/dev/null | python3 "$HOMELAB/infra/mini-metrics/engine-df.py" mini prod
      [ -S /var/run/docker-dev.sock ] && $D --context dev system df --format '{{json .}}' 2>/dev/null \
        | python3 "$HOMELAB/infra/mini-metrics/engine-df.py" mini dev
    } | curl -s -m8 -o /dev/null --data-binary @- "$VM" || true
  fi
  sleep 20
done
