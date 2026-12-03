# flotilla host agents on the homelab machines

## Why this exists

flotilla (RFC-0018, ADR-0006 in [chipi/flotilla](https://github.com/chipi/flotilla)) works a case on a
host through a small agent on that host, `flotilla-host`: a read-only allowlist of commands, plus the
few write actions a config names, signed by flotillad and capped per hour. On 2026-12-03 the operator
installed it on three of our machines. This page is the homelab side: what is on each machine, what
changed on the mini to go with it, how to check, upgrade and remove it, and what happened on the day.

What it does **not** repeat, because flotilla owns it: the per-host configs and why each read is or is
not allowed (chipi/flotilla-fleets `hosts/README.md` and `hosts/<host>/config.json`), the installer
(flotilla `deploy/host/install.sh`), and the protocol (ADR-0006).

## Quick reference

| What | Command |
|---|---|
| which agents are enrolled and connected | `flotilla host list` (CLI in the `flotillad` container, operator token on stdin), or the flotilla MCP `hosts_list` |
| status on the X3 | `systemctl status flotilla-host` |
| status on a Mac | `sudo launchctl print system/com.flotilla.host` |
| what an agent ran | its audit log: `/var/log/flotilla-host/audit.jsonl` (owned by `_flotilla`, mode 600) |
| revoke an agent (no access to the host needed) | `flotilla host revoke NAME` |
| upgrade the binary or config | from a flotilla checkout on the X3: `deploy/host/install.sh upgrade <ssh target> --ref <sha> --os ... --arch ... [--config FILE]` |

The flotilla CLI on the mini, with the operator's token on stdin, never on a command line:

```bash
docker exec -i -e FLOTILLA_TOKEN_FILE=/dev/stdin flotillad /usr/local/bin/flotilla host list < ~/flotilla/admin-marko.token
```

## What runs where (2026-12-03, 17:20Z)

| Agent name | Machine | Service | Built from | Allowlist (flotilla-fleets `hosts/<name>/config.json`) |
|---|---|---|---|---|
| `x3` | the X3 (`omarchy`) | systemd system unit `flotilla-host.service` | flotilla 67b600c | `disk.btrfs_df`, `disk.df`, `disk.mounts`, `host.uptime`, `mem.free`, `proc.top_rss` |
| `homelab` | the Mac mini | launchd daemon `com.flotilla.host` | flotilla 67b600c | `backup.rerun_observability` (write, 1 an hour), `disk.df`, `host.uptime`, `proc.top` |
| `macbook` | the MacBook | launchd daemon `com.flotilla.host` | flotilla 67b600c | `disk.df`, `host.uptime`, `proc.top` |
| `mini` | the Mac mini | — | flotilla efbf975 | revoked 2026-12-03 09:33:52Z, replaced by `homelab` |

The names are the metrics `instance` label of each host on purpose: flotillad sends a case's reads to
the host in its target (`host:<instance>/...`), so an agent under another name never gets its cases.
That is why the mini's agent was re-enrolled as `homelab` and `mini` revoked.

Each agent:

- runs as the system user `_flotilla` (on the X3: uid 958, in no other group), so it reads only what
  any user can read;
- dials out to `flotilla-hosts.tail6d0ed4.ts.net:8487` over the tailnet with a client certificate from
  enrolment (valid 30 days; the current ones end 2027-01-02) and a 30 s heartbeat; it opens no port;
- keeps its config, flotillad's root CA certificate and its environment in `/etc/flotilla-host/`
  (root-owned, read-only to the agent), its key and state in `/var/db/flotilla-host`, and its audit
  log in `/var/log/flotilla-host/audit.jsonl`;
- runs `/usr/local/libexec/flotilla-host/flotilla-host run -config /etc/flotilla-host/config.json ...`.

On the X3 the paths above are checked (`systemctl cat flotilla-host`, `ls -l /etc/flotilla-host`). On the
Macs the launchd label, user and binary are checked on the mini only; the MacBook's files are from the
same installer, not looked at.

### The one root action: the mini's backup rerun

The `homelab` agent may restart the observability database backup when flotilla's backup routine finds
it stale. The installer generated one sudoers file for it, `/etc/sudoers.d/flotilla-host` on the mini,
with one line:

```text
_flotilla ALL=(root) NOPASSWD: /bin/launchctl kickstart system/com.homelab.db-backup  # backup.rerun_observability
```

The file says not to edit it by hand: change the config in flotilla-fleets and reinstall, which
generates it again. The X3 and the MacBook have no sudoers entry.

### Network

The tailnet ACL (chipi/infra `tailscale/policy.hujson`) lets `tag:homelab-host`, `omarchy` (the X3) and
`laptop` reach tcp 8487 on flotilla-hosts. `laptop` was added on 2026-12-02 (chipi/infra #143, merged as
5900b05) for the `macbook` agent; the operator chose this host alone, "just for now". Nothing else on
the tailnet reaches 8487.

## What changed on the mini with it

The `homelab` name had to reach flotilla's own configuration on the mini (`~/flotilla/config/`, not in
any repo):

| File | Before | After |
|---|---|---|
| `worker-ops.env` | `ROUTINE_BACKUP_TARGET=host:mini` | `ROUTINE_BACKUP_TARGET=host:homelab` |
| `flotillad.yaml` line 50 | `host_metrics: {mini: homelab, dgx: dgx-llm-1, vps: prod-podcast}` | `host_metrics: {homelab: homelab, dgx: dgx-llm-1, vps: prod-podcast}` |

and in the fleets repo, chipi/flotilla-fleets `main` moved from d420ddc to b36f09d (the host configs,
`hosts/README.md`, and `operator/sops/backup-stale` applying to `homelab`). The mini runs it since
`deploy_fleets.sh b36f09d` (FLEETS DEPLOY PASS at sha-e6c5193, 2026-12-03 ~09:41Z), which also
recreated flotillad, the triage workers and both ops workers; `worker-ops-read` and
`worker-ops-act-host` both print `ROUTINE_BACKUP_TARGET=host:homelab`. A backup case on `host:homelab`
does not link back to the earlier `host:mini` cases as a recurrence.

### The admin token after a user rotate

`deploy_fleets.sh` pauses the triage routines while it restarts their workers, with the token in
`FLOTILLA_ADMIN_TOKEN_FILE` (`~/flotilla/admin-marko.token`, set in `~/flotilla/.env`). The operator
rotated user `marko`'s token on 2026-12-03 for the installs, and that file still held the old one: the
first deploy stopped with `HTTP 401: {"error":"unknown token"}` and `FLEETS DEPLOY FAIL: cannot pause
triage/cycle`, before anything was paused or switched. The file now holds the current token.

**After any `flotilla user rotate marko`, write the new token to `~/flotilla/admin-marko.token`** (mode
600, from a file or stdin, never a command line). `deploy_fleets.sh --check` does not test this token,
so a stale one shows up only at the pause step; reported to flotilla.

## Operations

### Install a new host

The operator runs it: each install needs sudo with a terminal on the host. From a flotilla checkout on
the X3 (`/work/flotilla/main`), with the dev Docker engine up (the binary is built there):

1. An enrolment token: `flotilla host enrolment NAME`. It is single use and expires in 15 minutes;
   keep it in a mode 600 file.
2. `deploy/host/install.sh install <ssh target> --ref <sha> --os linux|darwin --arch amd64|arm64
   --config <hosts/NAME/config.json with the signing key filled> --root <root.crt>
   --addr flotilla-hosts.tail6d0ed4.ts.net:8487 --server-name flotilla-hosts.tail6d0ed4.ts.net
   --token-file <file>`. The target `local` installs on the machine it runs on. It ends `INSTALL PASS`.
3. `flotilla host list`: the host is `connected` with the version built.

Run it in a real terminal, not through Claude Code's `!` prefix: sudo there has no terminal to ask for
the password and the run ends with only `EXIT=1`. The host must also be allowed to 8487 in the tailnet
ACL.

### Upgrade

Since flotilla 67b600c (ADR-0006 section 9 amendment) an agent updates itself: flotillad's image carries
signed agent builds in `/opt/flotilla/host-releases` (flotillad logs "host agent releases ...
signed=true" at start), and a connected agent new enough to update itself fetches the build for
flotillad's tag. From then on a flotillad deploy moves the agents too. Agents older than 67b600c do not
update themselves.

`deploy/host/install.sh upgrade <ssh target> --ref <sha> --os ... --arch ... [--config FILE]` replaces
the binary and, with `--config`, the config; the enrolment and key stay. It still changes an agent's
config, or moves an agent too old to update itself. It needs an ssh alias for the target and sudo
on the host.

After any upgrade, prove each host end to end: `flotilla host probe NAME host.uptime` (operator
token), then `flotilla host check`. On 2026-12-03 that read `HOST CHECK PASS: 3 hosts`.

### Remove

`flotilla host revoke NAME` first (cuts it off at flotillad), then `deploy/host/install.sh remove <ssh
target>`. Since flotilla cf5eaa7, `remove` refuses an enrolled agent without `--force`, because it
deletes the key and the next install needs a new enrolment token. For the mini, also delete
`/etc/sudoers.d/flotilla-host` if the installer has not, and point `ROUTINE_BACKUP_TARGET` and
`host_metrics` back at whatever replaces it.

## What happened at the installs (2026-12-03)

- **x3:** the first run through `!` printed only `EXIT=1`: sudo had no terminal. In a real terminal:
  INSTALL PASS. A first attempt in a MacBook terminal failed at `cd` (the flotilla checkout is on the X3).
- **macbook:** the install enrolled, then ended before the service was put in. On macOS, a config with no
  launchd action made the installer's label lookup fail under `set -e -o pipefail`. `install.sh upgrade
  macbook-agent --ref 5605d8c --os darwin --arch arm64` put the service in (UPGRADE PASS). Fixed in
  flotilla cf5eaa7.
- **homelab:** INSTALL PASS; then the same `remove && install` line was run again by mistake, which
  removed the working agent, and the re-enrolment was refused (the token was used). A fresh token and an
  install alone: INSTALL PASS, without a password prompt (the operator's user on the mini has
  passwordless sudo). `mini` was revoked at 09:33:52Z.
- The temporary files of the day were deleted afterwards: the operator's token copy on the X3, an
  `~/.ssh/config` with aliases for the two Macs, and the config backups on the mini.

## Not covered

- No read has run through flotillad on any of the three agents yet. The host-read step arrived with
  flotilla sha-238f098 (deployed on the mini 2026-12-03 11:30Z); no case has used it since. The
  allowlists are checked by the agents loading them, not by use.
- The backup rerun (the mini's one write) has not been triggered through flotilla.
- `dgx-llm-1` has a draft config and no agent; prod has neither.
- The MacBook's file layout and audit log are not checked (above).
- flotillad logged `versions: tolerated ... ops/{backup-monitor,case-review,process-change,rerun-backup,
  verify-backup} has recorded versions and no spec` at startup (routines renamed to `operator/` on
  2026-11-27). Their only version, v1, was retired on 2026-12-03 after the sha-238f098 deploy; a
  flotillad start without the line has not been seen yet.
- The sha-238f098 deploy left the X3's four bugfix workers (`w-bugfix-*-omarchy`, sha-e6c5193)
  disconnected: flotillad refuses a worker of another version. Their routines are stopped; upgrading
  them is flotilla's.
- No alert fires on an agent that stops connecting. `flotilla host list` shows it; nothing pages.
- The agents' certificates end 2027-01-02; renewal is not described here (flotilla ADR-0006).
