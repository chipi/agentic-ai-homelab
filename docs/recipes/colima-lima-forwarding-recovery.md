# colima / lima host↔VM forwarding — why it breaks, how to recover

**Applies to:** the Mac mini (`homelab`), which runs the whole observability +
LLM-gateway stack as Docker containers inside a **colima** VM.

**TL;DR:** The Mac host can lose its connection *into* the VM — the `docker` CLI, all
published loopback ports, and the metrics collectors go dead — **while every
container keeps running and every tailnet TLS node stays up for real
consumers.** The reliable fix is a **graceful `colima restart`**. The durable
fix is to stop depending on the host forward for anything that matters (see
[Make it more resilient](#make-it-more-resilient)).

A second, unrelated VM network failure (containers cannot open new **outbound**
connections; the forward is fine) has its own section:
[the VM cannot open new outbound connections](#a-different-failure-the-vm-cannot-open-new-outbound-connections).

---

## What colima and lima actually are

macOS cannot run Linux containers natively, so:

- **colima** ("Containers on Lima") runs Docker inside a **Linux VM** on the Mac.
- **lima** ("Linux Machines") is the layer colima sits on. It manages the QEMU
  VM *and* the bridge between the Mac host and the guest VM.
- On this box the VM runs under the **`_dockerhost`** service account; the docker
  socket lives at `/var/_dockerhost/.colima/default/docker.sock`, and a root
  **socat relay** (`com.homelab.docker-relay`) republishes it at the standard
  `/var/run/docker.sock` so tooling finds it.

### The fragile part: the host↔VM bridge rides on SSH

> **CORRECTED 2026-09-03 — the mux does not "half-open".** The guest journal
> (persistent at `/var/log/journal` inside the VM, and it SURVIVES a
> `colima restart`) shows that in **both** incidents sshd logged, at the break
> second:
>
> ```
> sshd[...]: Received disconnect from 192.168.5.2 port N:11: disconnected by user
> sshd[...]: Disconnected from user _dockerhost
> systemd[1]: Users.mount: Deactivated successfully.
> systemd[1]: session-5.scope: Deactivated successfully.
> ```
>
> Reason code `:11` is `SSH2_DISCONNECT_BY_APPLICATION` — a **clean,
> client-initiated disconnect**. A network transition, a half-open TCP, a guest
> stall, an OOM kill or a keepalive timeout each produce a *different* sshd line
> ("Connection reset by", "Timeout, client not responding"). So the master was
> **deliberately closed**: either `ssh -O exit`/`-O stop` from a mux client, or a
> signal (SIGTERM/SIGINT/SIGHUP) to the master process.
>
> **The trigger — who closes it — is still unidentified.** On 2026-09-03 no ssh
> process spawned at the break second, which argues for a signal over a freshly
> launched `-O exit`. The one string that settles it is `Killed by signal N` in
> `ha.stderr.log` (a signal prints it; `-O exit` prints nothing) — which is why
> the watchdog now copies that file whole and greps for it *before* any restart.
>
> Read the paragraph below as the *consequence* (the host loses its window into
> the VM, lima never rebuilds the master), not as the cause.


lima forwards two kinds of things **from the guest VM to the Mac host over an
SSH connection** (an SSH `ControlMaster` mux held open by the lima *hostagent*):

1. **The docker socket** — guest `/var/run/docker.sock` →
   host `/var/_dockerhost/.colima/default/docker.sock`. This is how the host
   `docker` CLI (and the socat relay) talk to the VM's dockerd.
2. **Every published container port** — a container publishing `127.0.0.1:4001`
   is reachable on the *Mac host's* `127.0.0.1:4001` only because lima forwards
   it. Same for `:8428` (VM), `:3000` (Grafana), `:9189` (the LiteLLM postgres
   exporter), `:9110-9112` (delivery workers), etc.

That SSH connection runs over QEMU's usermode network. **Any network transition
can drop or half-open it:** an internet outage, a Wi-Fi/Ethernet flap, a VPN
change, or a sleep/wake. When the TCP half-opens (the OS still thinks it's
alive), the hostagent keeps reusing the dead mux; new forward commands silently
fail and existing forwards stop relaying. **The VM and containers are
unaffected — they live entirely inside QEMU — but the host loses its window into
them.** In practice the hostagent does **not** reliably rebuild the forwards on
its own after a half-open break (confirmed 2026-08-18: cycling the SSH master +
`colima ssh` reconcile did **not** restore them; only a restart did).

---

## Symptoms — how to recognise this specific failure

The tell is **"the containers are fine but the host can't see them,"** and
crucially **real consumers are unaffected**:

| Signal | State when this breaks |
|---|---|
| `sudo -u _dockerhost … docker ps` (host CLI) | `Cannot connect to the Docker daemon at …/docker.sock` |
| Host loopback ports (`127.0.0.1:4001/:8428/:3000/:9189`) | `HTTP 000` (connection refused / timeout) |
| **`up{job="litellm-postgres"}` in VM** | **absent → "LiteLLM gateway down" alert FALSE-fires** |
| `mini_container_mem_bytes` / `container_uptime_seconds{box="mini"}` | stale / absent (host mini-metrics collectors are dead) |
| Delivery-worker board | stale (scraped via forwarded `:9110-9112`) |
| **`colima status` (as `_dockerhost`)** | **"colima is running"** — the VM is fine |
| **dockerd inside the VM** | **`active`, all containers `Up`** |
| **TLS nodes from another device** (`https://litellm.tail…ts.net/…`) | **`200` — consumers never noticed** |

> The false **"LiteLLM gateway down"** alert is the classic mis-read. The alert
> watches `up{job="litellm-postgres"}` as a dead-man's switch, and alloy scrapes
> that exporter via `host.docker.internal:9189` — a *forwarded* port. The forward
> dies → the metric vanishes → the alert fires, **even though LiteLLM is healthy
> and serving.** Always confirm litellm from a *different* tailnet device before
> believing it's down.

### Why the TLS nodes survive (and consumers don't notice)

The per-service `*.tail6d0ed4.ts.net` nodes are **caddy-tailscale (tsnet)**
endpoints running *inside* the caddy container. Each joins the tailnet directly
over WireGuard — external traffic reaches them **without touching the Mac host's
lima forwards**. So litellm/grafana/glitchtip/vm stay reachable for the fleet,
prod telemetry, and apps throughout the outage. (Note: from the mini *host
itself*, curling its own `*.ts.net` node can return `000` due to tailnet
hairpin routing — that is **not** a reliable health signal. Test from the DGX or
another device.)

---

## Diagnose (copy-paste, run from your Mac)

```sh
ssh -i ~/.ssh/homelab_mini -o IdentitiesOnly=yes homelab '
  export PATH=/usr/local/bin:$PATH
  DHENV="sudo -u _dockerhost env HOME=/var/_dockerhost PATH=$PATH"
  echo "-- VM alive? --";        $DHENV colima status
  echo "-- dockerd inside VM --"; $DHENV colima ssh -- sh -c "sudo systemctl is-active docker; sudo docker ps -q | wc -l"
  echo "-- host CLI (this is what breaks) --"; $DHENV docker ps >/dev/null 2>&1 && echo OK || echo "HOST SOCKET DEAD"
  echo "-- forwarded loopback ports --"
  for p in 4001 8428 3000 9189; do
    echo "  :$p -> HTTP $(curl -s -m4 -o /dev/null -w "%{http_code}" http://127.0.0.1:$p/ 2>/dev/null)"
  done'
# consumer reality check — from ANOTHER tailnet device (not the mini):
ssh ops@dgx-llm-1 'curl -s -m8 -o /dev/null -w "litellm TLS: %{http_code}\n" https://litellm.tail6d0ed4.ts.net/health/liveliness'
```

If the VM + dockerd are up, the host socket is dead, loopback ports are `000`,
**but** the DGX sees litellm `200` → this is the lima-forwarding break. Recover:

## Recover — graceful `colima restart`

The nudge (cycling the SSH master) is worth ~10s but usually fails. The reliable
fix is a restart. Use **`colima restart`, never `launchctl kickstart -k`** — the
`-k` SIGKILLs QEMU, which is an unclean power-off and **risks postgres/clickhouse
corruption**. `colima restart` does a graceful guest shutdown (QMP
`system_powerdown`, containers get SIGTERM) then boots and re-establishes every
forward.

```sh
ssh -i ~/.ssh/homelab_mini -o IdentitiesOnly=yes homelab '
  export PATH=/usr/local/bin:$PATH
  sudo -u _dockerhost env HOME=/var/_dockerhost PATH=$PATH colima restart'
```

- **~1.5 min end to end.** Bounces all containers → a brief blip and some lost
  in-flight prod telemetry (glitchtip / vm / umami) during the window. This is a
  **shared-state action — get operator approval per instance.**
- The `com.homelab.colima` launchd job is `RunAtLoad` only (no `KeepAlive`), so a
  manual `colima restart` does **not** race launchd.
- **Boot order:** `vm:8428` and the exporters come back in seconds; **litellm and
  grafana take ~30-60s more** to listen — a transient `000` on `:4001`/`:3000`
  right after restart is normal, keep polling.

### Post-restart validation

```sh
ssh -i ~/.ssh/homelab_mini -o IdentitiesOnly=yes homelab '
  export PATH=/usr/local/bin:$PATH
  DHENV="sudo -u _dockerhost env HOME=/var/_dockerhost PATH=$PATH"
  $DHENV docker ps --format "{{.Names}}" | wc -l          # expect ~29
  curl -s -m5 -o /dev/null -w "litellm :4001 %{http_code}\n" http://127.0.0.1:4001/health/liveliness
  pgrep -f "mini-metrics/push.sh" >/dev/null && echo "mini-metrics collector: up"'
# from the DGX: consumers + the dead-man's switch recovered
ssh ops@dgx-llm-1 '
  curl -s -m8 -o /dev/null -w "litellm TLS %{http_code}\n" https://litellm.tail6d0ed4.ts.net/health/liveliness
  curl -s -m8 "https://vm.tail6d0ed4.ts.net/api/v1/query" --data-urlencode "query=up{job=\"litellm-postgres\"}"'
```

Green = litellm `200` from the DGX, `up{job="litellm-postgres"}` back to `1`
(the false alert clears), and `mini_container_mem_bytes` fresh again.

---

### Incident 2026-12-04

- **Break 15:46:49Z** (the watchdog's master transition `11963 -> none`; capture
  `/tmp/forward-break-20261204-164649.txt`, a copy in `~/` on the mini). A new master came up at 15:47:30Z, but
  `/var/_dockerhost/.colima/default/docker.sock` kept refusing, so it did not heal. LiteLLM and Grafana answered
  `200` over TLS from the X3 throughout; host `:4001`, the host `docker` CLI and the hub page (500) were dead.
- **Guest side, from the capture:** `systemd-journald: Time jumped backwards, rotating` at 15:46:36Z, then sshd
  `Received disconnect ... 11: disconnected by user` at 15:46:42Z (a clean close from the host, as on 11-04). Containers
  were being created and removed every ~4 s just before (15:46:22–35Z, a different container each time), and qemu
  was at ~558% CPU.
- **Possible trigger, not shown:** about a minute before, a chat bake-off grading job (`chat-bakeoff`'s
  `calibrate_graders.py`) went to ~36 parallel requests through `homelab:4001`. With the 11-04 burst of ~60 Umami
  requests ~1.5 min before that break, it is the second break after a request burst through the forward. The
  bake-off now calls LiteLLM by its TLS name, which bypasses the forward.
- **Recovery:** `colima restart` on the operator's go, 15:55:43Z → 16:00:51Z (5 min, longer than the ~1.5 min
  above). Validation green at 16:01–16:02Z: 60 containers running (the "~29" above is out of date), no newly
  exited ones, `:4001` `200` after ~75 s, host docker rc 0, mini-metrics collector up, `up{job="litellm-postgres"}`
  `1`, LiteLLM TLS `200`.
- **Trap on the way:** `colima status` / `colima list` as the operator account say "not running" / "No instance
  found": the VM runs as `_dockerhost` (`ps` shows its qemu).

### Incident 2026-11-04

- **Break ~10:44Z:** the host socket and every forwarded port went dead, dockerd inside the VM `active` with 34
  containers, LiteLLM and Grafana `200` over TLS from the DGX and the X3. The guest sshd logged `Received
  disconnect ... :11: disconnected by user` at 10:44:43Z; no `Killed by signal` line. Trigger still unknown.
  ~1.5 min before, a hub job's first live run had sent ~60 Umami requests at once through the forward (not shown
  to be related; the job now sends one at a time, bf072e8).
- **The watchdog's capture:** `/tmp/forward-break-20261104-114512.txt`.
- **Its auto-restart:** stop step 10:53:07Z, start step done 10:57:31Z; everything back except `mosquitto`.
  It stopped cleanly with the rest and was not started again at either dockerd boot (unless-stopped, exit
  on SIGTERM like 20 others that came back). The home-automation session restarted it, and proposes
  `restart: always` for its three services; the cause stays unknown.

## Make it more resilient

Ranked by value. The first two remove the failure modes that actually hurt; the
rest reduce frequency or improve the signal.

1. **Scrape the critical exporters VM-internally, not via `host.docker.internal`.** — ✅ **DONE (2026-08-18)**
   *(highest value — kills the false-alert failure mode entirely)*
   alloy-homelab runs *inside* the VM but used to scrape the LiteLLM postgres
   exporter and the delivery workers by bouncing out to the Mac host's forwarded
   ports (`host.docker.internal:9189`, `:9110-9112`) — so a forward break vanished
   those metrics and false-fired the gateway-down alert. Now alloy joins
   `litellm_default` + `delivery_default` and scrapes the **containers directly by
   name** (`litellm-postgres-exporter:9187`,
   `delivery-{email,push,events}:{9110,9111,9112}`), immune to any host-forward
   break. (node_exporter stays on `host.docker.internal:9100` — it's a *native* Mac
   process, not a container.) Config:
   `infra/observability/hosts/homelab/{config.alloy,docker-compose.yml}`.

2. **A forward-health watchdog.** — 2a ✅ **DONE (2026-08-18)** · 2b opt-in
   - **2a (notify-first — DONE):** `infra/mini-metrics/forward-watchdog.sh` (launchd
     `com.homelab.forward-watchdog`) proves `docker ps` every 30s and heart-beats
     `mini_forward_up=1` over the *forwarded* `:8428`. Because the heartbeat rides
     the same forward, it stops the instant the forward breaks → the
     `mini-forward-down` alert fires (#3). Detect-only; it does **not** restart.
     **Auto-capture (added 2026-09-03):** on the FIRST failed probe of a break it
     dumps `/tmp/forward-break-<ts>.txt` — `ha.stderr.log` tail, `serial.log`
     OOM/panic grep, relay-log tail, `colima status`, and guest zombie census /
     top / dockerd / container list — **before** any recovery. The recovery
     itself (`colima restart`) recreates `ha.stderr.log`, which is exactly why
     the trigger was unidentifiable after *both* the 2026-08-18 and 2026-09-03
     breaks. Captures once per break (marker file, cleared when the forward
     returns); every guest probe is timeout-bounded so a wedged guest cannot
     stall the heartbeat loop. **Re-arm (2026-10-09):** the marker clears only after
     10 min of unbroken healthy probes, not on the first success — a wedged master
     let ~1 in 10 probes through on 2026-10-08 and the old re-arm took ~45 captures.
   - **2b (auto-restart — ENABLED 2026-10-09, operator-approved):** the watchdog
     runs `colima restart` itself when fewer than 5 of the last 20 probes (10 min)
     succeeded, `colima status` says the VM is up (it never starts a VM someone
     stopped), and no auto-restart ran in the last 2 h. The forensic capture runs
     first (first failed probe). A full break restarts ~8 min in; a 4-min planned
     restart does not trip it. One restart per 2 h: a break that survives it is
     left to the human, and `mini-forward-down` fires. Every auto-restart fires
     `mini-forward-autorestarted` for 1 h (otherwise a recovered break would be
     silent). Output: `/tmp/forward-watchdog.log`, `/tmp/forward-autorestart.log`.
     **Maintenance opt-out:** `touch ~/.forward-watchdog-no-autorestart` on the
     mini (operator account); remove it afterwards. Simulated before enabling over
     healthy, planned-restart, wedged, dead-past-cooldown, opt-out and stopped-VM
     probe sequences. **Live-tested 2026-10-09** by booting out the docker relay
     (the watchdog's probe fails, colima stays healthy): capture 06:48:30Z, auto
     `colima restart` 06:57:49Z -> done 07:00:08Z (rc=0, 2 m 19 s), all 31
     containers back, `mini-forward-autorestarted` firing 07:02Z,
     `mini-forward-down` only pending and cleared 07:03:50Z. To repeat: boot out
     `com.homelab.docker-relay`, wait ~10 min, bootstrap it again.

3. **Alert on the break itself, not on its shadow.** — ✅ **DONE (2026-08-18)**
   `mini-forward-down` in `infra/observability/backend/grafana/provisioning/alerting/rules.yaml`
   fires `warning` when `mini_forward_up` lands fewer than 5 samples per 10m, for
   10m (healthy is 17-20; changed from "no samples for 5m" on 2026-10-09, see the
   2026-10-08 incident) — `kind:infra`, routed to the operator email surface. Replaces the misleading false "LiteLLM down" alert with a signal
   that names the real cause and links this runbook.

4. **Reduce the triggering transitions.**
   Wired Ethernet over Wi-Fi, a stable uplink, and keeping the Mac awake
   (`caffeinate` — already holding sleep off) cut how often the SSH mux flaps.
   Doesn't eliminate internet outages, but lowers the rate. Ties into the
   headless-server work (ADR-0006 "Implementation update", `infra/engine/`).

5. **No clean lighter recovery exists today.**
   lima has no supported "re-forward without restarting the VM"; cycling the SSH
   master did not rebuild the forwards (tested 2026-08-18). Until that changes,
   `colima restart` is the recovery. (vz/virtiofs takes the `/Users` mount off
   the SSH master, which qemu+sshfs puts on it. An earlier note here said vz is
   Apple-Silicon-only; that is false — the `claude` account's colima has run
   `vmType: vz`, `mountType: virtiofs` on this Intel i7-8700B / macOS 15.7 since
   2026-10-08. Moving the production VM to vz is untested.)

---

## A different failure: the VM cannot open new outbound connections

Not the forward. Here the host→VM direction is fine (docker CLI, loopback ports and inbound
tailnet traffic all work), but **nothing inside the VM can open a new outbound
connection**: delivery's outbox polls time out, LiteLLM cannot reach providers, Alloy cannot
push, and the caddy-tailscale nodes' new connections stall (prod's trace exports to
`vtraces` time out). Connections that already exist keep working, which hides it.

**Why.** The VM's network is lima's user-v2 `limactl usernet` (gvisor-tap-vsock **v0.8.9**
in limactl 2.2.0). Its TCP forwarder admits **10 half-open outbound connections** at a time
(`tcp.NewForwarder(s, 0, 10, …)`) and dials with a plain `net.Dial`, no timeout. A
container that keeps connecting to hosts that do not answer holds all 10 slots until macOS
times each dial out, and every other SYN in the VM is dropped. Upstream raised it to 128
with a 30 s timeout in gvisor-tap-vsock 0.9.0; no lima release ships that yet
([#118](https://github.com/chipi/agentic-ai-homelab/issues/118)).

**Who fills it, so far always home-assistant** (it polls LAN/IoT devices):

| When | Trigger | Length |
|---|---|---|
| 2026-10-28 16:16-16:31Z | devices moved to a new VLAN; HA kept polling their old IPs | ~15 min |
| 2026-10-29 02:45-02:49Z | the UniFi gateway restarted; 11 HomeWizard devices behind it (polled every 5 s, 10 s timeout) hung at once | ~4 min |

Expect it again at every gateway restart until #118 lands or HA leaves the prod engine
([home-automation#1](https://github.com/chipi/home-automation/issues/1)).

**Detect.** `mini-metrics/push.sh` pushes `mini_vm_usernet_syn_sent` (slots held, every
loop) and `mini_vm_egress_ok{target="internet"|"lan"}` (an in-guest TCP connect to
1.1.1.1:443 / 192.168.0.1:443, every third loop, ~2m20s). Alerts in `rules.yaml`:
`mini-vm-usernet-slots-full` (warning, all 10 held ~2m), `mini-vm-egress-down` (muted since
2026-12-03, no internet for two probes in a row; Grafana could not send it anyway), `mini-vm-egress-lan-down` (warning, gateway
unreachable >10m).

**Find the holder** (read-only):

```sh
ssh -i ~/.ssh/homelab_mini -o IdentitiesOnly=yes homelab '
  export PATH=/usr/local/bin:$PATH
  DH="sudo -n -u _dockerhost env HOME=/var/_dockerhost PATH=$PATH"
  # slots held by the usernet process (10 = full)
  sudo -n lsof -nP -a -p "$(pgrep -f "limactl usernet")" -iTCP -sTCP:SYN_SENT | tail -n +2 | wc -l
  # which container holds them, and towards where
  $DH colima ssh -- sh -c "for c in \$(sudo docker ps -q); do n=\$(sudo docker inspect -f \"{{.Name}} {{.State.Pid}}\" \$c); p=\${n#* }; k=\$(sudo nsenter -t \$p -n ss -tan state syn-sent | tail -n +2 | wc -l); [ \$k -gt 0 ] && echo \"\${n% *} \$k\" && sudo nsenter -t \$p -n ss -tan state syn-sent | tail -n +2 | awk \"{print \\\$NF}\" | sort | uniq -c; done" </dev/null'
```

`colima ssh` reads stdin: keep the `</dev/null`, or it swallows the rest of a script.

**Recover.** Remove the cause, not the VM: stop or fix the container holding the slots
(2026-10-28: `docker stop home-assistant`, fix its config entries, start it; egress came
back within ~2 min). It clears by itself once the unreachable hosts answer again (a gateway
restart). **A `colima restart` does not help**: it empties the slots for a few
minutes and the same container fills them again.

---

## Incident of record

- **2026-08-18** — A ~1-hour internet outage half-opened the lima SSH mux; the
  host↔VM forwards died and did not self-heal. Presented as a **"LiteLLM gateway
  down"** alert. LiteLLM was healthy the whole time (`200` via its TLS node from
  the DGX); the real breakage was the vanished `up{job="litellm-postgres"}`
  dead-man's-switch metric plus a dead host docker CLI, dead loopback ports, and
  stalled mini-metrics collectors. Sleep was ruled out (`caffeinate` had held
  sleep off for 97 h). A non-disruptive SSH-master nudge failed; a graceful
  `colima restart` restored everything in ~1.5 min.

- **2026-09-03** — **Second occurrence, ~5 h** (04:03 -> 09:07), recovered by a
  graceful `colima restart`. **Trigger still unidentified** (see below).

  **Timeline (from `/tmp/docker-relay.log`):**
  `04:00:40` first socat `Broken pipe` — the mux half-opens and established
  forwards start failing mid-write; three more at `04:01:43`, `04:02:08`,
  `04:02:35`; `04:03:16` flips to `Connection refused` — the forwarded socket
  stops accepting entirely; `04:04` last `instance="homelab"` metric sample;
  `~04:08` `mini-forward-down` fires.

  **Blast radius, measured — a host control-plane outage, NOT a service outage.**
  Broke: the host `docker` CLI; every host loopback port
  (`:3000/:8428/:8090/:3001/:4000/:4001/:9428/:10428/:8888`); the host collectors
  (mini-metrics, dgx-scrape, forward-watchdog); the socat relay's upstream.
  Kept serving throughout: `dockerd` `active` with all 28 containers `Up`; every
  caddy tsnet node (all 9 Caddyfile upstreams are *container names*, so the
  consumer path never touches the host forward); DGX + prod-podcast telemetry
  ingest (continuous, zero gap 03:50-04:20 and beyond). Caddy's 502 rate was
  **lower** during the outage (11 in 5 h = 2.2/h) than in the 2.8 h before it
  (11 = 3.9/h) — i.e. no consumer-visible degradation.
  *Diagnostic trap:* probing from the Mac host measures the exact plane that is
  broken and makes a host-plane break look like a total outage. **Verify service
  health from another tailnet node** (e.g. the DGX) before concluding anything.

  **Detection worked as designed.** `mini-forward-down` fired within ~5 min and
  named the right cause; the 5 h was *response* time, not detection time. 2a's
  signal has now proven accurate on a real event — the precondition item **2b**
  was gated on.

  **The 2026-08-18 trigger did not reproduce.** No sustained network outage:
  `dgx-llm-1` (LAN) and `prod-podcast` (internet) both reported into
  VictoriaMetrics continuously across the break while only `instance="homelab"`
  stopped. Note also the mux is `ssh -p 50866 127.0.0.1` — host loopback into
  QEMU — which an external network transition does not traverse. A sub-minute
  blip stays possible (2 min metric resolution); operator context: laptop closed
  ~02:15, phone left the tailnet ~04:00 (time-correlates).
  Also **ruled out**: `db-backup` (runs 04:30, *after* the break); container /
  port-forward churn (`mini_docker_total` flat at **30** every 5 min,
  02:30-04:05) despite two other agents running Docker e2e tests on the box;
  guest resource exhaustion (guest disk 24 %, 13.5 G available, swap 0).

  **Guest state at diagnosis:** `lima-guestagent` pinned at **96.9 % CPU** with
  **109 zombies**; guest load 44 at 43.8 % idle; dockerd looping
  `"Could not send KILL signal to container process ... process already finished"`
  (health-probe `exec` reaping failing). After restart: **1 zombie**,
  guest-agent 11 %, load 3.1, host load 49 -> 8.

  **RESOLVED 2026-09-03 (guest journal) - the guest-agent livelock is a SYMPTOM.**
  The guest agent answered a `SyncTime` RPC at 04:03:09, six seconds before the
  break, and answered again within one second of reconnection at 09:03:36 - it
  was never unresponsive. Its high CPU is structural: it runs an eBPF ticker on
  `syscalls:sys_exit_bind`, so every `bind()` in any container (every DNS query
  across 29 containers) triggers a port rescan; it averaged 19% CPU for 15 days
  before any incident. Likewise the 109 zombies are health-check `wget`/`curl`
  execs parented by containerd-shim (not the guest agent, which is not a
  subreaper) - chronic since day one of the boot, driven by host overcommit.
  The 44% sys / load 44 is the sshfs corpse: `Users.mount` died with the master
  and six production containers bind-mount config from `/Users/...`, so they go
  D-state on a dead FUSE transport.

  **What actually happened:** sshd logged a clean client-initiated disconnect
  (`:11 disconnected by user`) at 04:03:15 - one second before socat's first
  `Connection refused`. Something closed the master; it did not break. No new
  ssh process spawned at that second (unified log), which points at a signal
  rather than an `-O exit`, though `ha.stderr.log` for that window was already
  destroyed by the restart. Also: lima issued **no new SSH session at all**
  between 04:03:16 and the 09:03 probe - direct proof it never rebuilds a dead
  master, only retries `-O forward` against a dead control socket every 10s.
  Suggestive but unproven: port `:8011` (a dev e2e container) accounted for
  **68 of 127** lima port-forward events on the following boot, and that
  container started at 04:02:07, ~68s before the break - heavy mux churn. It
  does not explain 2026-08-17, which had no docker activity beforehand.

  **Still open — WHO closed the master (a signal vs an `-O exit`).**
  Unresolvable here: `ha.stderr.log` was recreated by the restart, so lima's own
  view of 04:00-04:03 is gone. **Capture it BEFORE restarting next time** — that
  is the one artifact that would settle the trigger.

  **Relay-noise note (for anyone reading `/tmp/docker-relay.log` in a panic):**
  the refusal storm (~2.75/s; ~50 k today, ~140 k on 2026-08-18) is simply
  *outage duration x normal polling rate* — mini-metrics (~9 docker calls per
  20 s loop), forward-watchdog (1 per 30 s), plus hub regen / langfuse-check /
  agent tooling, each failing instead of succeeding. socat logs only failures,
  so the ~3 k/day baseline is the same polling with a >98 % success rate. It is a
  **symptom, not a load problem** — a refused UNIX-socket connect costs
  microseconds and did not contribute to the qemu CPU. The real cost is that the
  log has no rotation (28 MB, ~10 MB per outage).

- **2026-10-08** — **Third occurrence, ~7 h** (~15:59Z -> 23:13Z), a NEW mode: the
  master did not close, it **wedged**. PID 1299 stayed alive, every mux client got
  `muxclient: master hello exchange failed`, and two lima `-O forward`/`-O cancel`
  calls for guest port `:8013` (15:59Z, 16:07Z) hung for 7 h. Host `docker`
  returned `EOF`; loopback `:3000/:8428/:8090/:9428/:10428` returned nothing. Inside
  the VM all 31 containers were `Up`, and DGX + prod ingest never stopped.
  Killing the two hung clients did not free the master; a graceful
  `colima restart` (23:08:54Z -> 23:13Z) restored everything.

  **Detection half-worked.** The forward was not fully dead: `docker ps` still got
  through 1-3 times per 10m (heartbeats per hour fell 110 -> 19 -> 9 -> ... -> 1),
  and each lucky heartbeat resolved the `count[5m] < 1` rule — it changed state 38
  times in 48 h instead of holding. The capture re-armed on each success too (~45
  snapshots). Both fixed 2026-10-09 (rate-based rule, 10-min re-arm); the new rule
  replays PASS over 2026-08-19..10-09 — catches 09-03, 09-08..10 and 10-08, quiet
  through the 10-03 planned restart, where the old rule fired. Also fixed:
  `master_pid` matched any user's `ssh.sock [mux]` and had switched to another
  user's colima master after the restart.

  **Root-cause analysis (2026-10-09, from the 18:01 capture + full `ha.stderr.log`):**
  - *Trigger, evidenced:* at 15:59:10Z container `viewer-e2e-probe` started in
    this VM (`Up 2 minutes` at 16:01:51Z; guest kernel `eth0: renamed from
    veth8875f25` at the same second) and published `127.0.0.1:8013`. lima issued
    `ssh -O forward -L 127.0.0.1:8013:…` at 15:59:10Z; it never returned, and no
    mux command succeeded after it. The same shape preceded 2026-09-03 (dev e2e
    container on `:8011`, ~68 s before). Two of three incidents.
  - *Not sufficient alone:* the same VM ran 12 `-O forward`/`-O cancel` cycles
    for `:8012` between 12:10Z and 13:39Z that day, all fine.
  - *Load at the break:* guest dockerd logged health-check timeouts from 15:54Z;
    host `load5` 5.4 -> 19.3 and swap 2.2 -> 5.5 GiB at 16:00Z; guest CPU pressure
    `some avg300=57%` at 16:01Z. Load was back to ~7.6 by 16:10Z, but the master
    stayed wedged for 7 h, so load is at most the precondition.
  - *State:* the master (pid 1299) stayed alive in `Ss`; every later mux client
    either hung (`-O forward` 15:59Z, `-O cancel` 16:07Z) or got `master hello
    exchange failed`; data forwards succeeded only ~1 in 10. The guest journal
    has no disconnect for the master's own session.
  - *Upstream:* lima 2.2.0 (ours) starts the master with no
    `ServerAliveInterval` and never reconciles a broken master
    ([lima-vm/lima#5420](https://github.com/lima-vm/lima/issues/5420), dead
    master; ours is the wedged variant).
  - *Not established:* why OpenSSH's mux stops serving at that request. That
    needs the master's own state at the break (`sample`/`lsof` on the master
    pid), which the capture does not take yet.

## Related

- **Picking this up cold? Start here:** [Homelab triage — the first 15 minutes](homelab-triage-first-15-minutes.md)
- [Mac mini → observability host](mac-mini-observability.md)
- [Observability dependency & blast-radius map](../observability-dependency-map.md)
- [Consuming homelab services](consuming-homelab-services.md)
- Collector: `infra/mini-metrics/` · Self-monitor: `infra/observability/hosts/homelab/`
