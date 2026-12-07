#!/bin/bash
# DGX service health -> local VictoriaMetrics: TCP health-check each DGX service,
# emitting dgx_service_up{service}. host=dgx, instance=dgx-llm-1. Runs on the mini.
#
# METRICS + LOGS now ship from Grafana Alloy running ON the DGX (host/GPU/cadvisor/
# vLLM/ollama metrics + container logs -> mini). This script is trimmed to the ONE
# signal Alloy doesn't provide: dgx_service_up (TCP reachability of each service).
# It no longer scrapes dcgm/cadvisor/app /metrics — that would duplicate Alloy.
#
# Reached over the TAILNET (dgx-llm-1). TCP-open (not HTTP) is the health signal:
# inference servers saturate under load and stop answering HTTP /health promptly
# while still serving (MOSS during load tests) — a listening port is the honest
# "is it up". A crashed service closes its port (e.g. openai-whisper :8002).
DGX=dgx-llm-1
VM="http://localhost:8428/api/v1/import/prometheus?extra_label=host=dgx&extra_label=instance=dgx-llm-1"
VMPLAIN="http://localhost:8428/api/v1/import/prometheus"

# ONE ssh per cycle, not two — this is about login-session churn, not latency.
#
# Tailscale SSH creates a full systemd LOGIN SESSION per connection, and on the DGX the
# `ops` user has a graphical session target, so every connection starts and then tears down
# dbus, wireplumber, bluetoothd (registering ~14 A2DP endpoints, then unregistering them),
# xdg-document-portal and xdg-permission-store. Measured on the DGX over one 3h11m boot:
# 1,130 sessions, 1,108 of them from this script — a steady ~350/hour.
#
# The churn is worth removing on its own merits, but the sharper reason is DIAGNOSTIC. The
# host wedged three times on 2026-09-15/16 (#63, #65) and every post-mortem found the last
# journal lines were a session teardown. At ~6 sessions a minute that is the BASE RATE, not
# a clue: any moment is seconds from a teardown, so the journal tail carries no signal.
# Halving the rate does not fix the wedge — it makes the NEXT event readable.
#
# ControlMaster/ControlPersist was tried first and DOES NOT WORK here. Tailscale SSH is not
# OpenSSH's server; the mux master is created and immediately dies, so every call still pays
# for a new session. Measured against the live host:
#
#     ControlMaster: 4 calls -> 4 sessions
#     plain ssh    : 4 calls -> 4 sessions
#     ONE ssh, 2 cmds -> 1 session
#
# Do not re-add ControlMaster expecting it to help. Batching commands into a single
# connection is the only thing that reduces the count.
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)
# Separates the two payloads inside one connection's stdout.
SPLIT='@@dgx-scrape-split@@'
MSPLIT='@@dgx-scrape-mode@@'
ESPLIT='@@dgx-scrape-engine@@'
# docker system df every 30th inventory (~1 h)
ENGINE_EVERY=30
# openai-whisper (:8002) retired — speaches (:8000) won the #952 transcription
# bake-off; its files stay on the DGX but it's no longer a monitored service. The label
# stays "whisper" so the series and the dgx-services dashboard keep their history.
# :8003 is whichever vLLM the GPU mode puts there (prod-vllm, autoresearch, a judge),
# :8005 the translate vLLM, :8006 the llama-vision image reader (prod mode only), :9000
# coder-next; which of them SHOULD answer depends on the mode, so the hub reads dgx_gpu_mode
# below before calling a closed port red.
SVCS="ollama:11434 whisper:8000 diarization:8001 moss:8004 cadvisor:8080 dcgm:9400 vllm8003:8003 translate:8005 vision:8006 coder:9000"
# The TCP health checks need no SSH and run every 20 s. Only the container inventory
# SSHes in, and a container table does not need 20 s freshness: run it every 6th loop
# (~120 s), cutting DGX login sessions from ~180/h to ~30/h (#66). The first loop runs it.
INVENTORY_EVERY=6
loop=0
while true; do
  {
    for s in $SVCS; do
      n=${s%%:*}; port=${s##*:}
      # MOSS: /health must say "ok", not only accept a connection (operator, 2026-11-28; its "loading" answer
      # shows only while it stops, infra's reading of moss-server/app.py, but the route is the server's own word).
      if [ "$n" = moss ]; then
        curl -s -m2 "http://$DGX:$port/health" 2>/dev/null | grep -q '"status": *"ok"' && up=1 || up=0
      elif [ "$n" = vision ]; then
        # llama-server's /health is 200 only once the model is loaded (503 while loading), and needs no key
        curl -fs -m2 -o /dev/null "http://$DGX:$port/health" 2>/dev/null && up=1 || up=0
      else
        nc -z -G2 -w2 "$DGX" "$port" 2>/dev/null && up=1 || up=0
      fi
      printf 'dgx_service_up{service="%s"} %s\n' "$n" "$up"
    done
  } | curl -s -m8 -o /dev/null --data-binary @- "$VM"
  loop=$((loop + 1))
  if [ $(( (loop - 1) % INVENTORY_EVERY )) -ne 0 ]; then sleep 20; continue; fi
  # Compose-app inventory, mirroring the mini's compose_app_* metrics. The DGX's
  # cadvisor only exposes cgroup ids (no container names), so read `docker ps`
  # over keyless Tailscale SSH (mini -> dgx, ACL tag:homelab-host -> :22). Emits
  # compose_app_up/running/total{app,box="dgx"} to the PLAIN endpoint (no host/
  # instance labels — a per-box inventory metric, queried by box like the mini).
  # Non-fatal: an SSH/DGX hiccup skips this cycle, health checks above still ship.
  # total EXCLUDES cleanly-exited one-shots (Exited (0)); fall back to the raw count
  # when nothing runs, so a fully-stopped project still reads red (see mini-metrics).
  # per-container detail (name/state/uptime/port) for the DGX Containers table,
  # via the shared ctr.py (runs here on the mini over the SSH'd inspect output).
  CFMT=$(printf '{{.Name}}\t{{.State.Status}}\t{{.State.StartedAt}}\t{{index .Config.Labels "com.docker.compose.project"}}\t{{json .NetworkSettings.Ports}}\t{{.State.ExitCode}}\t{{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}')
  ENGINE_CMD=""
  if [ $(( (loop - 1) % (INVENTORY_EVERY * ENGINE_EVERY) )) -eq 0 ]; then
    ENGINE_CMD="echo '$ESPLIT'; docker system df --format '{{json .}}'"
  fi
  # BOTH payloads over ONE connection — see the SSH_OPTS note. Empty on any hiccup, which
  # just skips this cycle's inventory; the TCP health checks above have already shipped.
  DGX_OUT=$(ssh "${SSH_OPTS[@]}" ops@"$DGX" "
      docker ps -a --format '{{.Label \"com.docker.compose.project\"}}|{{.State}}|{{.Status}}'
      echo '$SPLIT'
      docker inspect \$(docker ps -aq) --format '$CFMT'
      echo '$MSPLIT'
      ~/agentic-ai-homelab/infra/dgx/bin/gpu-mode-swap.sh status --mode-only --no-color 2>/dev/null || true
      $ENGINE_CMD
    " 2>/dev/null) || DGX_OUT=""
  # The engine's disk by type, about hourly, in the same connection (engine-df.py, for the Hub's Docker disk
  # table). Taken off the end first: the mode parse below reads to the end of the output.
  case "$DGX_OUT" in
    *"$ESPLIT"*)
      printf '%s\n' "${DGX_OUT##*"$ESPLIT"}" \
        | python3 "$(cd "$(dirname "$0")" && pwd)/../mini-metrics/engine-df.py" dgx default \
        | curl -s -m8 -o /dev/null --data-binary @- "$VMPLAIN" || true
      DGX_OUT=${DGX_OUT%%"$ESPLIT"*}
      ;;
  esac
  # The GPU mode, from gpu-mode-swap.sh's read-only status (no lock, ~40 ms): prod, code,
  # research-vllm, judging-*, free, or BROKEN-BOTH. "free" covers both Ollama modes; the hub
  # tells them apart by whether :11434 and :8005 answer.
  case "$DGX_OUT" in
    *"$MSPLIT"*)
      MODE=$(printf '%s' "${DGX_OUT##*"$MSPLIT"}" | tr -d '[:space:]')
      case "$MODE" in ''|*[!A-Za-z0-9-]*) ;; *)
        printf 'dgx_gpu_mode{mode="%s"} 1\n' "$MODE" | curl -s -m8 -o /dev/null --data-binary @- "$VM" || true ;;
      esac
      DGX_OUT=${DGX_OUT%%"$MSPLIT"*}
      ;;
  esac

  printf '%s' "${DGX_OUT%%"$SPLIT"*}" \
    | awk -F'|' '$1!=""{a[$1]++; if($2=="running")r[$1]++; else if($3 ~ /^Exited \(0\)/)e0[$1]++}
        END{for(p in a){run=r[p]+0; tot=a[p]-(e0[p]+0); if(run==0)tot=a[p]; u=(run==tot && tot>0)?1:0;
          printf "compose_app_up{app=\"%s\",box=\"dgx\"} %d\ncompose_app_running{app=\"%s\",box=\"dgx\"} %d\ncompose_app_total{app=\"%s\",box=\"dgx\"} %d\n",p,u,p,run,p,tot}}' \
    | curl -s -m8 -o /dev/null --data-binary @- "$VMPLAIN" || true

  # `#*$SPLIT` yields the whole string when the marker is absent (SSH failed) — guard on it
  # so a failed cycle feeds ctr.py the docker-ps output instead of inspect lines.
  case "$DGX_OUT" in
    *"$SPLIT"*)
      printf '%s' "${DGX_OUT#*"$SPLIT"}" \
        | python3 "$(cd "$(dirname "$0")" && pwd)/../mini-metrics/ctr.py" dgx \
        | curl -s -m8 -o /dev/null --data-binary @- "$VMPLAIN" || true
      ;;
  esac
  sleep 20
done
