# AGENTS.md — infra/optiplex (the two OptiPlex boxes as deployment surfaces)

`ci-1` (tailnet `100.101.127.31`, service tag 4RLFK34) is the CI box of RFC-0011 B2: the private repos'
self-hosted runners; the X3's are on standby since 2026-12-23. `svc-1` (installed 2026-12-23, tailnet `100.108.94.75`, no services yet) takes services off
the mini in three waves (ADR-0016). Both run Ubuntu Server 26.04 LTS. Setup and the operator's steps:
[`README.md`](README.md). Deploy, status, logs and undo: `docs/recipes/optiplex-deploy.md`.

- **Deploy from `/srv/deploy/agentic-ai-homelab`, a checkout on `main` owned by the operator's account,
  never from a copy.** Every unit here (`alloy-optiplex`, `optiplex-host.timer`) is linked from it, and the
  runners read their files from `infra/x3/ci-runner/` in it: `git -C /srv/deploy/agentic-ai-homelab pull
  --ff-only` plus a restart (or a re-run of the idempotent script) deploys a change.
- **Root is the operator's account with passwordless sudo** (`/etc/sudoers.d/90-marko-nopasswd`, operator,
  2026-12-21, permanent): agents run `ssh marko@ci-1 'sudo -n …'`. sshd takes keys only, so the operator's
  GitHub keys are the one gate to root. Use it for the scripts and units of this folder, not for changes
  this folder does not describe; anything new (a package, a port, a service) is the operator's call first.
- **System units, not user units** (unlike the X3, where the operator's session is the deployment surface):
  the whole box is the deployment surface. The runners are the exception: they are `gh-runner`'s user units
  (`systemctl --user -M gh-runner@ …`), as on the X3.
- **Changes to `infra/x3/ci-runner/` reach both boxes.** The files are shared; each box's differences live in
  drop-ins and `/etc/ci-runner/host.env` written by `ci-runner-setup.sh` (slots, PATH, name prefix, label,
  disk caps). A change to a unit or `entrypoint.sh` restarts idle runners on both boxes through their sync;
  test it on one box first.
- **Never restart a runner that has a job**: the setup and `sync.sh` restart idle ones only. Registering a
  runner again (`register.sh`) replaces it; deleting one is in the repo's Settings and is the operator's call.
- **Metrics carry `box` = the hostname.** The `x3_ci_*` and `x3_storage_*` names are historical and shared
  with the X3; `box` tells the machines apart, and every alert and board on them aggregates by it.
- **ci-1 runs CI only.** No models, no services, no ad-hoc containers on its system engine. A job that needs
  something new on the box is a change to the runner image (`infra/x3/ci-runner/Dockerfile`).
- **A reboot after a kernel update is the operator's.** Unattended upgrades take security updates and never
  reboot; `bootstrap.sh` prints `NOTE a reboot is pending` when one is due. A reboot drops running jobs.
