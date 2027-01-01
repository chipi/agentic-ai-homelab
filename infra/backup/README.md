# backup — the mini's nightly backups

What the Mac mini backs up, where it goes, and how to restore. The design is
[ADR-0014](../../docs/adr/ADR-0014-homelab-backups-storage-box.md) (one restic repository and
sub-account per host on the Hetzner Storage Box); the X3 and DGX steps are still open there.

## Files

| File | What it does |
|---|---|
| `com.homelab.db-backup.plist` | LaunchDaemon, daily at 04:30: runs `dump-observability-dbs.sh` as root |
| `dump-observability-dbs.sh` | `pg_dump` of the observability config databases (GlitchTip, Umami, Langfuse), Home Assistant's `/config` and flotilla's store copies into `~/db-backups` (keeps 14), then `offsite.sh` and `restic-backup.sh mini …` |
| `offsite.sh` | Encrypts each file of the run with age to `offsite.recipients` and uploads it as one Release a night to the private repo chipi/homelab-backup (7 nightly + 4 Sunday releases kept) |
| `offsite.recipients` | The operator's age public key; the private key never touches the mini |
| `restic-backup.sh` | One restic snapshot of the host's backup set to its Storage Box repository; Sunday retention 7 daily, 4 weekly, 6 monthly |
| `test_dump_observability_dbs.sh` | Tests for the dump script |

## Signals

- `homelab_backup_last_success_timestamp{host}` (restic) → alert `homelab-backup-stale`.
- `homelab_backup_offsite_*` (the GitHub copy) → alert `homelab-backup-offsite-stale`.
- Log: `/tmp/com.homelab.db-backup.log` on the mini.

## Restore

- restic: the same env file (`~/.config/homelab-backup/restic.env`, mode 600), then
  `restic -o sftp.command="$RESTIC_SFTP_COMMAND" restore latest --host mini --target <dir>`.
  Without loading the env by hand (the way an agent restores): `bash infra/backup/restic-backup.sh --restore <host>
  <target-dir> <path>...` restores the latest snapshot's named paths under `<target-dir>`, with their full path. First
  used 2027-01-01 on svc-1: a Bathys raw file from snapshot d35b13b3 matched the live one by sha256.
- Off-site copy: `gh release download <tag> --repo chipi/homelab-backup`, then
  `age -d -i <key> f.age > f` with the operator's key.
