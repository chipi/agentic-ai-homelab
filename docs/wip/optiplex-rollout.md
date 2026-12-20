# OptiPlex rollout: ci-1 and svc-1

Two Dell OptiPlex Micro 7010s arrived on 2026-12-07: 16 GB DDR5 and a 512 GB NVMe each. Their roles: `ci-1`, the
CI box of [RFC-0011](../rfc/RFC-0011-ci-runner-fleet.md) B2, and `svc-1`, which takes services off the Mac mini.
The provisioning scripts are on the branch `optiplex-provision` (`infra/optiplex/`, not merged); none of them has
run on a real box yet.

## Steps

1. **Both machines up.**
   - The operator: BIOS (storage AHCI/NVMe not RAID, AC Recovery Power On, no BIOS password), then Ubuntu
     Server 24.04 (whole disk, no encryption, OpenSSH with the SSH identity imported from GitHub `chipi`),
     then Tailscale.
   - An agent: `infra/optiplex/bootstrap.sh ci-1|svc-1` (Docker, the deploy checkout, Alloy, SSH key-only).
   - Done when both report to the mini (hub and Grafana).
2. **`ci-1` runs CI, the X3 as extension.**
   - `infra/optiplex/ci-runner-setup.sh` sets up the runners, with 5 slots and a cap from the box's own CPU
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

- **RAM.** Both boxes go to 32 GB (operator, 2026-12-07):
  - `ci-1` gets both fitted 16 GB sticks, a dual-channel pair. CI is CPU-bound before memory-bound (RFC-0011
    B2: peak 26.9 GiB with 6 jobs, CPU at its cap in bursts), and compiles gain from the bandwidth.
  - `svc-1` gets one 32 GB DDR5 SODIMM (Kingston KVR56S46BD8-32). It runs single-channel until a second
    identical stick takes it to 64 GB, if the services moved from the mini need it.
  - Check first that the fitted sticks are DDR5.
  - Rerun `ci-runner-setup.sh` after each change, and register the runners again: the disk caps are written at
    registration.
- **Corsair 2x32 GB DDR4 (Mac memory).** It fits the mini (Macmini8,1, DDR4-2666 SODIMM) but not the Dells. The
  operator is likely to sell it; the mini stays at 32 GB.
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
