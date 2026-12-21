# infra/optiplex — the two OptiPlex boxes

Two Dell OptiPlex Micro 7010 (Intel 13th gen, 512 GB NVMe, 16 GB RAM now and 32 GB in a few days), on
Ubuntu Server 26.04 LTS (chosen 2026-12-21; the scripts also accept 24.04):

| Box | For | Gets |
|---|---|---|
| `ci-1` | the CI box of [RFC-0011](../../docs/rfc/RFC-0011-ci-runner-fleet.md) B2: the private repos' runners, off the X3 | `bootstrap.sh`, then `ci-runner-setup.sh` |
| `svc-1` | services; which ones move there is for an ADR to decide | `bootstrap.sh` only |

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
| Job slots | `CI_SLOTS_TOTAL=8` in `ci-runner@.service` | 5, by a drop-in `~gh-runner/.config/systemd/user/ci-runner@.service.d/50-slots.conf` the setup writes (RFC-0011 B2: the first week's slot waits set the number). To change it, edit the `SLOTS=` line in the script and run it again. |
| Disk budget (item 21) | 16 GB downloads + 10 GB engine per runner | from the disk: (disk size − 40 GB for the system − 80 GB that must stay free) / 16 runners (item 26: player 5, common 3, infra 3, integration 3, studio 2), split 60/40. On a 468 GiB root that is 12 + 9 GB per runner, 336 GB at 16 runners, 92 GB free. `entrypoint.sh` enforces it at every container start (`CI_CACHE_GB`, `CI_ENGINE_GB`, which `register.sh` copies into each runner's env file). |
| Runner name, label | `x3-<repo>-<n>`, `x3` | `ci-1-<repo>-<n>`, `linux-x64` (RFC-0011 items 7-8; no `x3` label) |

`ci-runner-setup.sh` writes `/etc/ci-runner/host.env` (root-owned) with the name prefix, the label and the
two caps. `register.sh` and `sync.sh` in `infra/x3/ci-runner/` read it when it exists; without it they are
the X3's, unchanged. The caps reach a runner through its env file at registration: after a size change,
register the runners again (or edit `CI_CACHE_GB`/`CI_ENGINE_GB` in `~gh-runner/ci-runner/<instance>.env`).

## The operator's steps, at each box

1. **BIOS** (F2 at boot): no setup or admin password; storage mode AHCI/NVMe, not RAID/RST (Ubuntu's
   installer does not see a RAID-mode disk); AC recovery: Power On; Secure Boot on (Ubuntu's shim signs).
2. **Installer**, Ubuntu Server 26.04 LTS: the whole disk, no encryption; **if it offers LVM, give the root
   volume the whole disk** (the default is half of it, and `ci-runner-setup.sh` fails the disk check on half);
   OpenSSH server with "import SSH identity from GitHub: `chipi`"; your account, and the hostname `ci-1` or
   `svc-1`.
3. **Tailscale**, on the box after the first boot:
   `curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up`, then approve the node. The
   tailnet name is the hostname at that moment, so set it first (step 2).
4. Tell the agent the box is on the tailnet.

## The agent's steps (from the X3)

```bash
# 1. get in, and put the bootstrap on the box (the deploy checkout does not exist there yet)
ssh <operator>@ci-1 true
scp ~/deploy/agentic-ai-homelab/infra/optiplex/bootstrap.sh <operator>@ci-1:
# 2. the base; ends BOOTSTRAP PASS. -t: sudo may ask for the operator's password.
ssh -t <operator>@ci-1 'sudo bash ./bootstrap.sh ci-1'
# 3. ci-1 only: the runners' base; ends SETUP PASS. Run from the checkout bootstrap.sh made.
ssh -t <operator>@ci-1 'sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/ci-runner-setup.sh'
# 4. per runner (an agent writes a registration token to a mode-600 file on the box); ends REGISTER PASS
gh api -X POST repos/chipi/<repo>/actions/runners/registration-token -q .token \
  | ssh <operator>@ci-1 'umask 077; cat > ~/tok-<repo>-<n>'
ssh -t <operator>@ci-1 'sudo bash /srv/deploy/agentic-ai-homelab/infra/x3/ci-runner/register.sh <repo> <n> ~/tok-<repo>-<n>'
```

The scripts are read from the deploy checkout's `main`: until this branch is merged, the checkout on the box
needs `git -C /srv/deploy/agentic-ai-homelab fetch && git -C /srv/deploy/agentic-ai-homelab checkout optiplex-provision`, and the `scp` in
step 1 comes from the dev tree. Re-run the scripts after any change; they are idempotent. A `FAIL` line
names its step; `bootstrap.sh` does not harden sshd until `~/.ssh/authorized_keys` has a key, and says so.

### Moving the X3's runners (RFC-0011 B2; not done by these scripts)

For each repo, with the same runner counts as the X3 (player 5, common 3, infra 3, integration 3, studio 2):

1. Register the runners on ci-1 as above. They carry `linux-x64`; workflows asking for `[self-hosted, x3]`
   do not reach them yet.
2. Per RFC-0011 item 8, change one repo's `runs-on` at a time to `[self-hosted, linux-x64]` (one line per job).
   While the X3 runners still run, they take `linux-x64` jobs only if registered with that label too: add it
   to them first (item 8), or accept that a repo's jobs wait for ci-1 only.
3. When no workflow names `x3`: delete the X3 runners in each repo's Settings, then on the X3 stop and
   disable (not delete) their units, so they can be started again if ci-1 fails.
4. Rollback: workflows back to `[self-hosted, x3]`; start the X3 units and register them again.

Record per-job durations from the CI collector on the X3 before the move, as B2 asks, to compare ci-1's first week.

## Undo

Each script's header has its own undo list: `bootstrap.sh` (Alloy, the sshd drop-in, the journal cap, apt
sources, Docker, the checkout) and `ci-runner-setup.sh` (runners, the user, the cap, `/etc/ci-runner`, the
AppArmor profile). Neither undoes the hostname or the timezone. To take a box out of service: undo the
runners first (delete them in each repo's Settings), then `sudo tailscale logout`.

## Not covered

- **Nothing here was run.** The scripts were written and syntax-checked on another machine; the boxes were
  not reachable. The first real run is the test. The parts most likely to need a fix: the AppArmor profile
  for `rootlesskit` (and whether `nsenter` in `ci-runner@.service` is allowed under the same restriction),
  `systemctl --user -M gh-runner@` on Ubuntu's systemd 255, and the Docker signing-key fingerprint pinned in
  `bootstrap.sh`, written from memory of Docker's docs.
- `dockerd-rootless.sh` is pinned to moby `docker-v29.7.2`; apt installs the current `docker-ce`, which may be newer.
- Which services `svc-1` runs: for an ADR. Its Alloy ships host metrics and journal warnings only.
- ci-1's runner metrics (`x3_ci_*`, `ci-sizes.prom`) are written by `sync.sh` with `box="ci-1"` but nothing
  pushes them: an `x3-host.sh` equivalent, the `gh_runner_up{machine="ci-1"}` series from the mini's
  collector (without it `sync.sh` never restarts a runner GitHub shows offline), the Grafana dashboard and the
  CI-tab rows for a second box, and alert rules for ci-1 (`x3-ci-disk-low` and the others name the X3) are not built.
- Tailscale ACLs, ufw, and SSH access for other agents.
- BIOS power limit above 35 W (RFC-0011 B2 asks to check it), fan and thermal behaviour under a sustained burst.
- Swap: Ubuntu's default 4 GB swapfile only; `MemoryHigh` is the pressure valve.
- A reboot after kernel updates is the operator's; unattended upgrades never reboot.
- Backups of either box (the runners hold nothing that is not rebuilt from the repos).
