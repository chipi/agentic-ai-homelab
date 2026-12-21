# OptiPlex deploy — ci-1 and svc-1

## Why this exists

The two Dell OptiPlex Micro 7010 boxes are deployment surfaces next to the mini, the DGX and the X3:
`ci-1` runs the private repos' CI runners (RFC-0011 B2), `svc-1` will take services off the mini. Both
are set up by two idempotent scripts from a deploy checkout on `main`, so what runs is always what the repo
says. Rules for agents:
[`infra/optiplex/AGENTS.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/optiplex/AGENTS.md);
the scripts and what each step does:
[`infra/optiplex/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/optiplex/README.md).

## Quick reference

All from the X3 (or any machine with the operator's SSH key), over the tailnet.

| What | Command |
|---|---|
| deploy a change | `ssh marko@ci-1 'git -C /srv/deploy/agentic-ai-homelab pull --ff-only && sudo -n bash /srv/deploy/agentic-ai-homelab/infra/optiplex/bootstrap.sh ci-1'` (ends `BOOTSTRAP PASS`) |
| deploy a runner change | the same pull, then `sudo -n bash /srv/deploy/agentic-ai-homelab/infra/optiplex/ci-runner-setup.sh` (ends `SETUP PASS`; restarts idle runners only) |
| status | `ssh marko@ci-1 'systemctl status alloy-optiplex optiplex-host.timer --no-pager; sudo -n systemctl --user -M gh-runner@ list-units "ci-runner@*" "docker@*" --no-pager'` |
| logs | box: `journalctl -u optiplex-host -u alloy-optiplex -n 50`; runners: `sudo journalctl _UID=$(id -u gh-runner) -n 50`; sync: `/srv/ci-runner-src/log/sync.log`. Warnings and worse also reach VictoriaLogs (`instance:ci-1`) |
| a runner's container log | `sudo -u gh-runner env XDG_RUNTIME_DIR=/run/user/$(id -u gh-runner) DOCKER_HOST=unix:///run/user/$(id -u gh-runner)/e-<repo>-<n>/docker.sock docker logs --tail 50 ci-runner-<repo>-<n>` |
| register a runner | see [Register a runner](#register-a-runner) |
| reboot | the operator's call (it drops running jobs) |

## One-time setup

The operator's steps at the box (monitor and keyboard; README "The operator's steps"): BIOS, Ubuntu Server
26.04 LTS with OpenSSH and the GitHub keys of `chipi`, the sudoers rule at the console, Tailscale. Then, from
the X3:

```bash
scp ~/deploy/agentic-ai-homelab/infra/optiplex/bootstrap.sh marko@ci-1:
ssh marko@ci-1 'sudo -n bash ./bootstrap.sh ci-1 </dev/null'          # BOOTSTRAP PASS — ci-1
ssh marko@ci-1 'sudo -n bash /srv/deploy/agentic-ai-homelab/infra/optiplex/ci-runner-setup.sh </dev/null'   # SETUP PASS
```

`bootstrap.sh` grows the root volume to the whole disk when the installer left LVM space free (it gives `/`
100 GB by default), so the installer's storage screen can be left as it is.

### Register a runner

```bash
gh api -X POST repos/chipi/<repo>/actions/runners/registration-token -q .token \
  | ssh marko@ci-1 'umask 077; cat > ~/tok-<repo>-<n>'
ssh marko@ci-1 'sudo -n bash /srv/deploy/agentic-ai-homelab/infra/x3/ci-runner/register.sh <repo> <n> ~/tok-<repo>-<n> </dev/null'
```

It ends `REGISTER PASS — ci-1-<repo>-<n> is listening for jobs`, and the token file is gone. The first start
of each runner builds its image in its own engine (a few minutes). ci-1 has the X3's counts: player 5,
common 3, infra 3, integration 3, studio 2.

## Verification

- `ssh marko@ci-1 'sudo -n true'` succeeds without a prompt; `sshd -T` shows `passwordauthentication no`.
- GitHub: each repo's Settings → Actions → Runners lists `ci-1-<repo>-<n>` online with the label `linux-x64`.
- VictoriaMetrics: `node_load1{instance="ci-1"}` (Alloy), `service_up{box="ci-1"}` 1 for `alloy-optiplex`,
  `tailscaled`, `docker` and `ci-runner-sync`, `optiplex_host_last_push_timestamp{box="ci-1"}` under a minute
  old, `x3_ci_slots_total{box="ci-1"}` 5. A series pushed seconds ago is not yet in query results.
- Grafana: the alert rules `ci1-silent`, `optiplex-host-stale` and `optiplex-storage-errors` are loaded,
  and the CI rules (`x3-ci-*`) aggregate by `box`.

## Undo

Each script's header has its undo list. To take ci-1 out of CI: delete its runners in each repo's Settings
(jobs then wait for the X3's), then follow `ci-runner-setup.sh`'s undo, then `bootstrap.sh`'s, then
`sudo tailscale logout`.

## Troubleshooting

- **`fork/exec /proc/self/exe: operation not permitted` from rootlesskit:** two AppArmor profiles for
  `/usr/bin/rootlesskit` (26.04 ships `/etc/apparmor.d/rootlesskit`). `ci-runner-setup.sh` removes its own when
  the distro's exists; run it again.
- **`nsenter: failed to execute sysctl`:** the engine's PATH lacks `/usr/sbin`. The drop-in
  `~gh-runner/.config/systemd/user/docker@.service.d/50-path.conf` adds it; `ci-runner-setup.sh` writes it.
- **The hostname became `Ubuntu`:** an old `bootstrap.sh` (before 2026-12-21) let `/etc/os-release`'s `NAME`
  overwrite the box name. Pull and run it again; it sets the hostname back.
- **A runner shows offline on GitHub:** `sync.sh` restarts it once it has been offline 15 minutes and idle,
  unless every runner is offline at once (GitHub's side). Its log says which.
