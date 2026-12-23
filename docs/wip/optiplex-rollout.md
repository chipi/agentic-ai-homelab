# OptiPlex rollout: ci-1 and svc-1

Two Dell OptiPlex Micro 7010s arrived on 2026-12-07: 16 GB DDR5 and a 512 GB NVMe each. Their roles: `ci-1`, the
CI box of [RFC-0011](../rfc/RFC-0011-ci-runner-fleet.md) B2, and `svc-1`, which takes services off the Mac mini.
The provisioning scripts are on the branch `optiplex-provision` (`infra/optiplex/`, not merged); none of them has
run on a real box yet.

## Status (2026-12-21)

- **ci-1 is up and runs CI beside the X3.** Ubuntu 26.04.1, both scripts pass (`BOOTSTRAP PASS`, `SETUP PASS`; the
  first run's four fixes are in `infra/optiplex/README.md`), 16 runners `ci-1-<repo>-<n>` registered with the
  X3's counts and the label `linux-x64`, `optiplex-host` pushing, in the hub (Hosts and CI), the CI runners board
  (`$box`) and the alert rules (per box; `ci1-silent`, `optiplex-host-stale`, `optiplex-storage-errors`).
- **Pilot, chipi/infra (operator: "pilot one repo first"):** its five self-hosted jobs ask for
  `[self-hosted, linux-x64]` since 12b0b8e, and the X3's three infra runners carry `linux-x64` too, added through
  the API. The first run went 5/5 green, two jobs on ci-1. That push went to main directly and bypassed the
  repo's pull-request rule (the agent did not check the ruleset first).
- **Fixed 2026-12-23: a Dell charger with ci-1's own plug.** The same loop now takes 0.80 s on ci-1, against 0.93 s on
  the X3 (load 5); max clock 4,600 MHz. The swap: runners drained idle, ci-1 shut down 08:49Z, back 09:37Z; the XFS
  runner folder mounted at boot, 16/16 runners online on GitHub, the two alert silences removed. Still to do:
  rebase and merge #198 and #126, and redo the day's ci-1 measurements, both on the operator's go.
- **ci-1 ran at 800 MHz (found 2026-12-21, fixed 2026-12-23).** It is powered by a 7020's 180 W Dell
  adapter through a barrel converter; the converter does not pass the adapter's ID line, so the BIOS cannot tell
  the wattage and holds the CPU at its minimum clock. Evidence: one busy core at 804 MHz (hardware maximum 4,600,
  turbo on, `max_perf_pct` 100, 49 °C, no thermal-throttle events), and a single-thread Python loop of 20 million
  additions took 4.42 s on ci-1 (idle) against 0.93 s on the X3 (load 19). Every heavy suite timed out there
  (Common `make test` at 75% after 35 min, Player's at 35% after 54 min). The supplier sent the wrong adapter;
  the operator is getting a Dell one with ci-1's own plug.
  - Until then Common and Player stay on the X3 (their PRs #198 and #126, which move them to the shared label,
    wait); ci-1 takes infra, Studio and Integration.
  - After the swap: run the same loop (`python3 -c` timing `for i in range(20000000): s+=i`); about 1.0-1.3 s
    means the cap is gone. Then rebase and merge #198 and #126.
  - The day's measurements on ci-1 (slots, thread caps, "ci-1 is slower per core", whether a ci-2 is needed)
    were taken at a fifth of its speed: redo them after the swap. svc-1 gets the same check if it is powered
    through a converter.
- **Open:**
  - the other four repos move after a day of clean runs, on the operator's go;
  - the X3 runners' `linux-x64` lives only on GitHub: registering one again drops it unless the X3's runner env
    files (`RUNNER_LABELS`) get it, which needs the operator's sudo on the X3;
  - the X3 keeps its 8 slots for now (the option to cut it to 2-3 is not taken);
  - svc-1: not installed.

## Steps

1. **Both machines up.**
   - The operator: BIOS (storage AHCI/NVMe not RAID, AC Recovery Power On, no BIOS password), then Ubuntu
     Server 26.04.1 LTS (2026-12-21: chosen over 24.04; the scripts' 24.04 check is to be adapted) (whole disk, no encryption, OpenSSH with the SSH identity imported from GitHub `chipi`),
     then Tailscale.
   - An agent: `infra/optiplex/bootstrap.sh ci-1|svc-1` (Docker, the deploy checkout, Alloy, SSH key-only).
   - Done when both report to the mini (hub and Grafana).
2. **`ci-1` runs CI, the X3 as extension.**
   - `infra/optiplex/ci-runner-setup.sh` sets up the runners, with 8 slots (5 from 2026-12-21 to 12-23, while it was throttled) and a cap from the box's own CPU
     and memory.
   - Decision open: RFC-0011 B2 (2026-11-29) takes CI off the X3 entirely, because of its local models. The X3
     runs no models since 2026-12-07, so keeping it as extension is now an option.
   - GitHub has no overflow setting: any idle runner with a matching label takes the job. So the X3 would serve
     as a peer with fewer slots (proposal: 2-3, from 8), behind the same `linux-x64` label.
3. **CI defaults to `ci-1`.**
   - Workflows move from `[self-hosted, x3]` to `[self-hosted, linux-x64]`, one repo at a time (RFC-0011
     items 7-8).
   - The first week's job durations are compared with the X3's.
   - Done when every private repo is green on `ci-1`.
4. **Migration plan for the mini's services**, as the ADR for the two boxes, for the operator's go:
   - an inventory of each service's memory, disk and data;
   - what stays on the mini and what moves;
   - the order, one window per service, backups first, a rollback per move.

   The mini's load (VictoriaMetrics, 30 days to 2026-12-07): `mini_mem_used_percent` was 77% in the busiest 5%
   of the time and 91% at peak. Swap was 2.5 GB at the median and 12.3 GB at peak (cause not looked at).
   Containers use 8.5 GB now.
5. **`svc-1` prepared for what step 4 moves**: storage layout, backups (ADR-0014), routing. Then the moves,
   one service at a time.

**Waiting tenants** (tell each one when its box is ready: the host name, how agents reach it, which Docker engine
or context, and where data and state live):

- **Outpost** (`chipi/outpost`, was robotics-lab; session "robotics lab", 2026-12-20): its stack, Mission Control and the Observatory (compose
  project `robotics-lab` as of 2026-12-20, today on the X3's shared `default` engine), moves to the new machines instead of the X3's
  `staging` engine; its X3 staging cut-over is withdrawn.

## Hardware

- **RAM** (checked in the BIOS, 2026-12-21): the Dells take **DDR4** SODIMMs, not DDR5 as assumed on 2026-12-07.
  - `ci-1` (service tag 4RLFK34, i5-13500T, 6P+8E, 20 threads): both original 16 GB sticks, 32 GB DDR4-3200, dual
    channel. CI is CPU-bound before memory-bound (RFC-0011 B2: peak 26.9 GiB with 6 jobs).
  - `svc-1`: the operator's Corsair 2x32 GB DDR4 kit (Mac memory, DDR4-2666), 64 GB; to confirm in its BIOS at first
    boot. The Kingston DDR5 stick is not needed.
  - Rerun `ci-runner-setup.sh` after any memory change, and register the runners again: the disk caps are written at
    registration.
- **Disk.** RFC-0011 sized the CI box at 1 TB; it has 512 GB, so the runner caches get a tighter budget. A
  second NVMe depends on the exact model (Micro Plus 7010: two M.2 slots, from memory, unchecked): look it up
  with `dmidecode -s system-product-name` once Ubuntu runs. If one is added: 1 TB with DRAM cache, not a
  DRAM-less 2230 such as the Kioxia BG5.

## Open in the scripts (from the implementer's report)

- **Unchecked guesses:**
  - Ubuntu 24.04's AppArmor restriction on user namespaces (a profile for `rootlesskit`; whether the `nsenter`
    in `ci-runner@.service` passes);
  - the Docker key fingerprint;
  - the layout of the Alloy release zip.
- **The pins:** `dockerd-rootless.sh` stays pinned to moby v29.7.2 while apt installs the current docker-ce.
- **Not built yet:**
  - `ci-1`'s runner metrics are written but not pushed;
  - no Grafana CI board or alerts for `ci-1`;
  - no firewall (ufw) or Tailscale ACLs.
- **The Ubuntu installer's root volume:** with LVM it gets half the disk by default. The operator unticks LVM
  (2026-12-07), so `/` takes the whole disk; the setup fails with a hint if `/` is too small.

## Rack, network and power (operator, 2026-12-07)

- **Rack:** a GeeekPi DeskPi RackMate T1 (10", 8U, 200 mm deep). The two Dells first; the DGX later, on its own
  2U shelf with free space above it (cooling: `docs/reference/dgx-spark-hardware-issue.md`). The power strip goes on the
  rear rails behind the switch or the patch panel.
- **Switch:** a UniFi Flex 2.5G (5 or 8 ports), adopted into the house UniFi controller.
- **Remote console:**
  - The Dells have vPro: Intel AMT is turned on in the BIOS and MEBx at install (KVM redirection, no user
    consent), with a reserved IP, reachable from the house network only.
  - The DGX gets an IP-KVM and a metered smart plug when it moves.
- **UPS:** none at first. A line-interactive, pure-sine UPS of ~1000-1500 VA, with NUT on `svc-1`, is a
  prerequisite before the first prod service moves to `svc-1`.
