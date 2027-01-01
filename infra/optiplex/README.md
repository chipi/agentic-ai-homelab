# infra/optiplex — the two OptiPlex boxes

Two Dell OptiPlex Micro 7010 (Intel 13th gen, 512 GB NVMe; ci-1 32 GB DDR4, svc-1 64 GB DDR4), on
Ubuntu Server 26.04 LTS (chosen 2026-12-21; the scripts also accept 24.04):

| Box | For | Gets |
|---|---|---|
| `ci-1` | the CI box of [RFC-0011](../../docs/rfc/RFC-0011-ci-runner-fleet.md) B2: the private repos' runners, off the X3 | `bootstrap.sh`, then `ci-runner-setup.sh` |
| `svc-1` | services off the mini, in three waves ([ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md)) | `bootstrap.sh` only |

| Piece | What it does |
|---|---|
| `bootstrap.sh <ci-1\|svc-1>` | as root, idempotent: hostname, apt upgrade, base packages, security-only unattended upgrades (no reboot), UTC, sshd keys-only (only if the operator's `authorized_keys` is non-empty), Docker Engine from Docker's apt repo, a 1 GB journal cap, the deploy checkout `/srv/deploy/agentic-ai-homelab`, Grafana Alloy ([`hosts/optiplex/`](../observability/hosts/optiplex/README.md)). Ends `BOOTSTRAP PASS` or `BOOTSTRAP FAIL`. |
| `ci-runner-setup.sh` | ci-1 only, as root, idempotent: the port of [`../x3/x3-ci-runner-setup.sh`](../x3/x3-ci-runner-setup.sh) to Ubuntu, using the X3's [`ci-runner/`](../x3/ci-runner/README.md) files from where they are. Ends `SETUP PASS` or `SETUP FAIL`. |

## What differs from the X3

| | X3 | ci-1 |
|---|---|---|
| Packages | pacman | apt: `rootlesskit` from `docker-ce-rootless-extras`, `uidmap`, `slirp4netns`, `dbus-user-session` |
| Rootless engines | as is | plus an AppArmor profile for `rootlesskit` (Ubuntu 24.04 and later deny user namespaces to unconfined programs) |
| Login shell of `gh-runner` | `/usr/bin/nologin` | `/usr/sbin/nologin` |
| Cap | 20 of 32 CPUs, 48 GB | computed from the machine at each run: all logical CPUs but the 2 highest-numbered (the E-cores), all RAM but 3 GB; `MemoryHigh` 7/8 of `MemoryMax`. **Run `ci-runner-setup.sh` again after the RAM goes to 32 GB.** |
| Job slots | `CI_SLOTS_TOTAL=8` in `ci-runner@.service` | 8 (5 from 2026-12-21 to 12-23, while ci-1 ran at 800 MHz behind a barrel converter), by a drop-in `~gh-runner/.config/systemd/user/ci-runner@.service.d/50-slots.conf` the setup writes. To change it, edit the `SLOTS=` line in the script and run it again. |
| Disk budget (item 21) | 16 GB downloads + 10 GB engine per runner | from the disk: (disk size − 40 GB for the system − 80 GB that must stay free) / 16 runners (item 26: player 5, common 3, infra 3, integration 3, studio 2), split 60/40. On a 468 GiB root that is 12 + 9 GB per runner, 336 GB at 16 runners, 92 GB free. `entrypoint.sh` enforces it at every container start (`CI_CACHE_GB`, `CI_ENGINE_GB`, which `register.sh` copies into each runner's env file). |
| Runner name, label | `x3-<repo>-<n>`, `x3` | `ci-1-<repo>-<n>`, `linux-x64` (RFC-0011 items 7-8; no `x3` label) |
| Users | one, `gh-runner` | two pools since 2026-12-27: `gh-runner` for every repo but chipi/infra, and `gh-runner-infra` (`sudo CI_POOL=infra bash ci-runner-setup.sh`; home mode 700, its own sub-ids from 270000, XFS image `/srv/ci-runner-infra.xfs` 120 GB, source folder `/srv/ci-runner-src-infra`, 3 slots, 600% CPU and 8 GB) for chipi/infra's three runners, which hold prod's SSH key. A job is root in its container and that root is its user's uid, so one user's jobs could read each other's work folders. Register infra's runners with `sudo CI_RUNNER_USER=gh-runner-infra bash ../x3/ci-runner/register.sh infra <n> <token-file>`. Not yet in `optiplex-host.sh`'s CI metrics (it reads `gh-runner` only). |

`ci-runner-setup.sh` writes `/etc/ci-runner/host.env` (root-owned) with the name prefix, the label and the
two caps. `register.sh` and `sync.sh` in `infra/x3/ci-runner/` read it when it exists; without it they are
the X3's, unchanged. The caps reach a runner through its env file at registration: after a size change,
register the runners again (or edit `CI_CACHE_GB`/`CI_ENGINE_GB` in `~gh-runner/ci-runner/<instance>.env`).

## The operator's steps, at each box (monitor and keyboard; ci-1 done 2026-12-21)

1. **BIOS** (F2 at boot): storage mode AHCI/NVMe, not RAID (Ubuntu's installer does not see a RAID-mode disk);
   AC Recovery: Power On; Secure Boot on. On ci-1 all three were already set. **Intel AMT is enabled, but its
   MEBx (Ctrl+P) needs a BIOS admin password**, so remote KVM and "no BIOS password" exclude each other: without
   an admin password there is no remote console, only SSH over Tailscale (ci-1's choice so far).
2. **Installer**, Ubuntu Server 26.04 LTS from a USB stick (front SS port, F12, the UEFI entry): the whole disk,
   no encryption. The installer gives the LVM root volume 100 GB; leave it, `bootstrap.sh` grows it to the
   whole disk. OpenSSH server on, password authentication off, "import SSH key from GitHub: `chipi`"; your
   account, and the server name `ci-1` or `svc-1`.
3. **At the console after the first boot**, passwordless sudo for your account (operator, 2026-12-21:
   permanent; with keys-only SSH, the key is the gate to root):
   `echo 'marko ALL=(ALL) NOPASSWD:ALL' | sudo tee /etc/sudoers.d/90-marko-nopasswd >/dev/null && sudo chmod 440 /etc/sudoers.d/90-marko-nopasswd && sudo visudo -c`
   (ends `parsed OK`; `bootstrap.sh` keeps the rule as it is).
4. **Tailscale**: `curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up`, then open the printed
   URL and approve the node. The tailnet name is the hostname at that moment.
5. Tell the agent the box is on the tailnet. The monitor and keyboard can go.

## The agent's steps (from the X3)

The commands, the runner registration and verification are in `docs/recipes/optiplex-deploy.md`. In short:
`scp` `bootstrap.sh` to the box and run it with `sudo -n` (ends `BOOTSTRAP PASS`), then on ci-1
`ci-runner-setup.sh` from the deploy checkout (ends `SETUP PASS`), then `register.sh` per runner. Re-run any
script after a change; they are idempotent. A `FAIL` line names its step.

### Moving the X3's runners (RFC-0011 B2; not done by these scripts)

For each repo, with the same runner counts as the X3 (player 5, common 3, infra 3, integration 3, studio 2):

1. Register the runners on ci-1 as above. They carry `linux-x64`; workflows asking for `[self-hosted, x3]`
   do not reach them yet.
2. Per RFC-0011 item 8, change one repo's `runs-on` at a time to `[self-hosted, linux-x64]` (one line per job).
   While the X3 runners still run, they take `linux-x64` jobs only if registered with that label too: add it
   to them first (item 8), or accept that a repo's jobs wait for ci-1 only.
3. When no workflow names `x3`: delete the X3 runners in each repo's Settings, then on the X3 stop and
   disable (not delete) their units, so they can be started again if ci-1 fails.
   State on 2026-12-23: no workflow names `x3`. The X3 runners have had `linux-x64` removed through the
   API, so they take no jobs. They are on passive standby: `sudo bash infra/x3/ci-runner/standby.sh off`
   stops them, their engines and the sync timer, and keeps them registered (`on` starts them again; GitHub
   removes a runner offline for 14 days, so after that each needs `register.sh` first). The two
   runner-offline alerts leave machine x3 out.
4. Rollback: workflows back to `[self-hosted, x3]`; start the X3 units and register them again.

Record per-job durations from the CI collector on the X3 before the move, as B2 asks, to compare ci-1's first week.

## Memory protection (ADR-0017)

`svc-1` carries the staging environments beside the homelab services. `systemd/system.slice.d/50-services-memory-low.conf`
gives `system.slice`, where every service container runs, `MemoryLow=16G`. Each stage's slice has its own
`MemoryMax` (rehearsal: `user-999.slice`), and stage containers set `oom_score_adj: 500` in their overlay.

```sh
ssh marko@svc-1 'sudo install -d /etc/systemd/system/system.slice.d && sudo tee /etc/systemd/system/system.slice.d/50-services-memory-low.conf >/dev/null && sudo systemctl daemon-reload' \
  < infra/optiplex/systemd/system.slice.d/50-services-memory-low.conf
ssh marko@svc-1 cat /sys/fs/cgroup/system.slice/memory.low   # 17179869184
```

Undo: delete that file on svc-1 and `sudo systemctl daemon-reload`.

`systemd/user-999.slice.d/60-stage-below-services.conf` gives rehearsal's slice `IOWeight=25`, against the services' default
100, so under disk contention the stage gets a quarter of the services' share, and `TasksMax=8192`, so a fork loop in the
stage can't use up the host's process table. Installed the same way into `/etc/systemd/system/user-999.slice.d/`; check
with `cat /sys/fs/cgroup/user.slice/user-999.slice/io.weight` (`default 25`) and `pids.max` (`8192`).

## Stage runners (ADR-0017)

Two GitHub Actions runners run on svc-1 as rehearsal, each a user unit in `/var/lib/rehearsal/.config/systemd/user/`:

| Runner | Repo | Label | Unit | Folder |
|---|---|---|---|---|
| `svc-1-rehearsal` | chipi/closelistening-integration | `svc1-rehearsal` | `rehearsal-runner` | `~rehearsal/actions-runner` |
| `svc-1-stage` | chipi/infra | `svc1-stage` | `rehearsal-runner-infra` | `~rehearsal/actions-runner-infra` |

## fintel's stage (ADR-0017)

`stage-fintel/setup.sh` (operator's go, 2026-12-29) sets up fintel's stage on the pattern of Close Listening's; infra owns
the stack itself. Run as root from the deploy checkout, with a chipi/infra registration token file; it ends `SETUP PASS`.

| What | Where |
|---|---|
| User | `stage-fintel`, uid 995, home `/var/lib/stage-fintel`, lingering; no sudo, not in the docker group |
| Cap | `user-995.slice`: `MemoryMax=12G`, `MemoryHigh=10G` (from 8G/7G on 2026-12-30: file cache held it at the soft limit), `CPUQuota=600%`, `IOWeight=25`, `TasksMax=8192` |
| Engine | `stage-fintel-docker` (rootless, user unit), context `svc1-stage-fintel`, socket `/run/user/995/docker.sock` |
| Ports | `28400-28499` on svc-1's tailnet address `100.108.94.75` only (never 0.0.0.0); 28400 is the web |
| Name | `https://stage-fintel.tail6d0ed4.ts.net` -> `100.108.94.75:28400` (`../reverse-proxy/Caddyfile`), tailnet only |
| Runner | `svc-1-stage-fintel`, chipi/infra, labels `self-hosted, svc1-stage-fintel`, unit `stage-fintel-runner`, folder `~stage-fintel/actions-runner`; `DOCKER_HOST` is its own engine |
| Data | `/var/lib/stage-fintel/data/`: `incoming/` (marko's, group-readable: the operator's starting copy goes here), `backups/`, `secrets/` (700: the GlitchTip DSNs and Langfuse keys) |
| Observability | GlitchTip `fintel-stage`, Langfuse `fintel-stage`, the hub's "fintel stage" tab and svc-1 section; alerts labelled `environment="stage"` are muted (`policies.yaml`) |

Status: `sudo systemctl --user -M stage-fintel@ status stage-fintel-docker stage-fintel-runner`. The guard below covers
uid 995 and its block. Undo: the header of `stage-fintel/setup.sh`.

`svc-1-stage` exists because the stage pulls prod's private release images, and the pull tokens are chipi/infra secrets. Its
unit and `.env` set `DOCKER_HOST=unix:///run/user/999/docker.sock`. Its jobs get rehearsal's limits: no sudo, no
homelab Docker, the slice caps and the network guard below. Status:
`sudo -u rehearsal env XDG_RUNTIME_DIR=/run/user/999 systemctl --user status rehearsal-runner-infra`.


## Bathys's stage (ADR-0017)

`stage-bathys/setup.sh` (operator's go, 2026-12-30) is the same playbook as fintel's. The Bathys session owns the stack
(web, api, Postgres, a jobs container run by hand); v1.0.0 deploys by hand from its release runbook.

| What | Where |
|---|---|
| User | `stage-bathys`, uid 994, home `/var/lib/stage-bathys`, lingering |
| Cap | `user-994.slice`: `MemoryMax=8G`, `MemoryHigh=6G` (from 6G/4G on 2026-12-30: file cache held it at the soft limit), `CPUQuota=400%`, `IOWeight=25`, `TasksMax=8192`. A normal week's peak with 1.2's feeds worker is 2.1 GB |
| Temporary window | Bathys 1.2.0's first Monday recompute (2027-01-04 from 09:00Z, two runs of about 8 min at up to 8.4 GB, over the 8G): the one-shot root timer `bathys-mem-window.timer` adds `user-994.slice.d/60-bathys-mem-window.conf` (`MemoryHigh=11G`, `MemoryMax=13G`) at 08:00Z that day (operator, 2027-01-01). When Bathys reports both runs done: `rm` that drop-in, `systemctl daemon-reload`, disable and delete `bathys-mem-window.{timer,service}` in `/etc/systemd/system`, then check 6G/8G |
| Engine | `stage-bathys-docker`, context `svc1-stage-bathys`, socket `/run/user/994/docker.sock` |
| Ports | `28500-28599` on `100.108.94.75` only; 28500 is the web |
| Name | `https://stage-bathys.tail6d0ed4.ts.net` -> `100.108.94.75:28500`, tailnet only |
| Runner | `svc-1-stage-bathys`, chipi/infra, labels `self-hosted, svc1-stage-bathys`, unit `stage-bathys-runner`; for infra's deploy workflow when it comes |
| Data | `/var/lib/stage-bathys/data/`: `incoming/`, `backups/`, `secrets/` (700: the GlitchTip DSNs) |
| Observability | GlitchTip `bathys-stage` (unused until the app reports errors), the hub's "Bathys stage" tab and svc-1 section; no Langfuse project or LiteLLM key: the app calls no models |

Acting as the user: `sudo -u stage-bathys env HOME=/var/lib/stage-bathys XDG_RUNTIME_DIR=/run/user/994 docker --context svc1-stage-bathys ...`
(its shell is nologin, so `sudo -iu` does not work).
## Stage network guard (ADR-0017)

A stage's containers could open the homelab's own ports on svc-1, the Umami and LiteLLM databases included.
`stage-guard/stage-guard.nft` refuses that. Traffic from the stage users (rehearsal, uid 999; stage-fintel, uid 995; stage-bathys, uid 994) to svc-1 itself, its Docker
networks (`10.230.0.0/16`, `172.16.0.0/12`) or the LAN (`192.168.0.0/16`) passes only to DNS, Langfuse (18061), LiteLLM
(18070), VictoriaMetrics, Logs and Traces (18072-18074) and the stages' own 28300-28599. Everything else gets a reset,
and refusals log as `stage-guard refused:` in the kernel log (6 lines a minute at most). The rule doesn't touch the
TLS names, the DGX or the internet: they aren't svc-1's addresses.

- **Why `ct original`:** a rootless engine's traffic leaves from the user's slirp4netns process, so the socket owner is
  the stage user. But Docker rewrites a published port to its container's address and port before this hook. So the rule
  matches the port the stage asked for, not the rewritten one.
- **Why its own unit:** `stage-guard.service` loads only its own table. The stock `nftables.service` would load
  `/etc/nftables.conf`, which can flush the whole ruleset, Docker's included.
- **A new stage user:** add its uid to `stage_uids`. **A new port a stage needs:** add it to `allowed_tcp`.

```sh
cd infra/optiplex/stage-guard
ssh marko@svc-1 'sudo nft -c -f /dev/stdin' < stage-guard.nft          # syntax check, loads nothing
ssh marko@svc-1 'sudo tee /etc/stage-guard.nft >/dev/null' < stage-guard.nft
ssh marko@svc-1 'sudo tee /etc/systemd/system/stage-guard.service >/dev/null' < stage-guard.service
ssh marko@svc-1 'sudo systemctl daemon-reload && sudo systemctl enable --now stage-guard && sudo systemctl restart stage-guard'
ssh marko@svc-1 'sudo journalctl -k --since -1h | grep "stage-guard refused"'
```

Tested on 2026-12-25 from a container in rehearsal's engine. Before the rule, both databases were open; after it, they
and Grafana were refused, while Langfuse, LiteLLM, VictoriaMetrics, the TLS names, the DGX, the stage's own port and
pypi.org stayed open. Undo: `sudo systemctl disable --now stage-guard` (its stop removes the table).

## Undo

Each script's header has its own undo list: `bootstrap.sh` (Alloy, the sshd drop-in, the journal cap, apt
sources, Docker, the checkout) and `ci-runner-setup.sh` (runners, the user, the cap, `/etc/ci-runner`, the
AppArmor profile). Neither undoes the hostname or the timezone. To take a box out of service: undo the
runners first (delete them in each repo's Settings), then `sudo tailscale logout`.

## Not covered

- **svc-1's services** (ADR-0016): Outpost (robotics lab), searxng, translation-service and three eval catalogs
  since 2026-12-23. Its Alloy ships their container logs; no alert checks them (none did on the mini either).
  They publish on svc-1's tailnet address in 18000-18099, which only the mini's Caddy may reach
  (`tag:svc-host`, chipi/infra#178); `bootstrap.sh svc-1` sets `net.ipv4.ip_nonlocal_bind=1` so they start even
  before Tailscale has the address at boot.
- **svc-1 also hosts the release load gate** (`rehearsal/`): a native runner for chipi/closelistening-integration,
  as user `rehearsal`, capped at the P-cores and 24 GB, with a prod-matched corpus Postgres.
- **What ran on ci-1 (2026-12-21) and what the first run fixed:** both scripts pass. The first run found four
  things, now fixed in the scripts: `/etc/os-release`'s `NAME` renamed the box to `Ubuntu`; 26.04 ships its own
  AppArmor profile for `rootlesskit`, and ours beside it broke both; Ubuntu keeps `sysctl` in `/usr/sbin`, which
  the shared `docker@.service` PATH lacks (a ci-1 drop-in adds it); the cap's cpuset was checked before
  `gh-runner`'s user manager existed.
- `dockerd-rootless.sh` is pinned to moby `docker-v29.7.2`; apt installs the current `docker-ce` (29.10.2 on ci-1).
- Jobs reach ci-1 only where a workflow asks for `linux-x64` (RFC-0011 item 8). The pilot repo is chipi/infra;
  the other four stay on `[self-hosted, x3]` until the operator moves them.
- The X3's own `x3-host.sh` and `x3_host_last_push_timestamp` stay as they are; the OptiPlex boxes push
  `optiplex_host_last_push_timestamp{box}`.
- `dir-usage` (the X3's per-directory disk scan) does not run on the OptiPlex boxes.
- ufw: none. ci-1 opens no ports and takes SSH over Tailscale only; svc-1 is `tag:svc-host` (above).
- BIOS power limit above 35 W (RFC-0011 B2 asks to check it), fan and thermal behaviour under a sustained burst.
- Swap: Ubuntu's default swapfile only; `MemoryHigh` is the pressure valve.
- Backups of ci-1 (the runners hold nothing that is not rebuilt from the repos). svc-1 is backed up nightly
  (`svc1-backup.timer`, ADR-0014).
