# X3 maintenance window: plan (2026-12-28)

The X3's kernel refuses some reads of Docker's image layers ("fs-verity … FILE CORRUPTED!"), and Docker builds and
pulls fail with `input/output error`. This plan updates the system and reboots the X3, then checks that the errors
stop. The operator plans the date within 24 hours of 2026-12-28. Issue: chipi/agentic-ai-homelab#194. Background:
the "X3 maintenance window" section of [NEXT_STEPS](NEXT_STEPS.md).

## What is wrong

- **The mechanism.** `/` is btrfs with `compress=zstd:3`. Docker's containerd keeps image layers under
  `/var/lib/containerd`, with fs-verity on: each file carries a hash tree, and the kernel checks every read against
  it. Some freshly written layers read back different from what was written, and the kernel refuses the read.
- **How often.**
  - November: 68 kernel lines on 9 files, each at the end of a large `docker build` or `docker commit`.
  - The 14 days to 2026-12-28: 222 lines. FILE CORRUPTED 164 on 12-21, 40 on 12-24, 3 on 12-25; the last on
    12-25 14:45 (`dm-0`). The CI runners were off, so it is not only CI builds.
- **Why not the disk.** btrfs device stats are all 0; NVMe SMART shows no critical warning, 0 media errors and no
  error-log entries (2026-11-21). The same block read twice gave two answers. That points at the read path (btrfs
  compression with fs-verity, in this kernel), not the stored data. It is the best fit, not proven.
- **What has not changed.** Kernel `linux-omarchy 7.2.5-3`, `containerd 2.3.5`, `docker 29.7.2`, `btrfs-progs 7.1`,
  all since 2026-09-30.

## What runs on the X3 (2026-12-28)

| What | How it stops | How it comes back |
|---|---|---|
| The 16 CI runners | off already, until 2027-01-05 | unchanged |
| flotilla's remote workers (`flotilla-host.service`, `flotilla-remote-*` containers) | flotilla pauses its X3 routines; `systemctl stop flotilla-host` | the unit starts at boot |
| The robotics lab's staging engine (`docker-staging`, `containerd-staging`) | the robotics lab session stops what it runs | the units start at boot |
| The rehearsal stack (`rhx-*` containers) | database's session stops it | database starts it |
| Test databases (`podcast-scraper-test-db-*`, about 20) | each session's own; they stop with the engine | recreated by the tests |
| The assistant evals (`assistant-eval-*`) | the eval session | the eval session |
| Interactive agent sessions (tmux) | each finishes or pauses its work | restarted by the operator |

## The window

Time needed: about 1 hour, most of it the checks after the reboot.

1. **Announce, a day before.** One message to every session that runs work on the X3 (flotilla, robotics lab,
   computer vision, database, public, ingestion, eval, player): the time, and "finish or pause by then".
2. **Freeze, 15 minutes before.**
   - No `docker build`, `docker commit` or large pull on the X3.
   - Record the baseline:
     - `journalctl -k --since -7d | grep -c "FILE CORRUPTED"`.
     - The package versions above (`ls /var/lib/pacman/local | grep -E "^(linux-omarchy|containerd|docker|btrfs-progs)-[0-9]"`).
     - `docker --context dev ps`.
3. **Stop the work** in the table above. Check with `docker --context dev ps` and `systemctl list-units --state=running`.
4. **Update** (the operator, in a terminal): `sudo pacman -Syu`.
   - Read what moved, especially the kernel, containerd, docker and btrfs-progs.
   - If the kernel did not change, say so: the reboot still clears the running state, but the main hypothesis is
     then untested.
5. **Reboot.** `sudo reboot`. Check that the X3 is back on the tailnet (`tailscale status`) and that `docker` and
   `containerd` are active.
6. **Prove the read path** (the session on the X3):
   - Pull and build something large on the dev engine. Proposed: rebuild one image the sessions use, a few GB.
     Then read it back: run a container from it.
   - Then check `journalctl -k --since "-1 hour" | grep -c "FILE CORRUPTED"`. Expected: 0.
7. **Bring the work back:** flotilla, staging and the rehearsal stack. Tell the sessions.
8. **Watch for 3 days** with the same kernel-log count once a day, and record the result in #194.

## If it comes back

1. Stop btrfs compressing new containerd files: `sudo btrfs property set /var/lib/containerd compression none`. It
   affects new files only. To undo, set it to `zstd`. Untested; it fits the pattern.
2. Rebuild what failed, and watch again.
3. Still failing: try a newer kernel, or report it upstream (similar: Red Hat bug 2399898).
4. Keep fs-verity on (operator, 2026-11-21): it is what catches this. Without it, the same bad reads would land in
   images silently.

## Rollback

- **A bad kernel or a failed boot:** downgrade the kernel package from pacman's cache (`/var/cache/pacman/pkg`; it
  held 4 `linux-omarchy` packages on 2026-12-28). Whether the boot menu offers the previous kernel is not checked
  (`/boot` is not readable without sudo): the operator checks before the window, and keeps a USB installer to hand.
- **A Docker or containerd regression:** downgrade those two packages from the same cache, then restart the engines.

## Decisions for the operator

- The date and hour; before 2027-01-05, when the X3's runners return.
- Whether the update includes everything (`-Syu`) or only the kernel and container stack. Arch supports only full
  updates, so the plan uses `-Syu`.
- Who runs the `sudo` steps (4, 5 and the btrfs property): the operator, in a terminal.
