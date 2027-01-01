#!/bin/bash
# One restic snapshot of this host's backup set into its own repository on the Hetzner Storage Box
# (ADR-0014: one repository and one sub-account per host). On success it pushes
# homelab_backup_last_success_timestamp{host} to VictoriaMetrics (alert: homelab-backup-stale). On
# Sundays it also applies the ADR's retention (7 daily, 4 weekly, 6 monthly) and prunes.
#
#   restic-backup.sh <host> <path>...
#
# The repository, its password file and the sftp command come from RESTIC_ENV_FILE (default
# ~/.config/homelab-backup/restic.env, mode 600). Restore: the same env, then
#   restic -o sftp.command="$RESTIC_SFTP_COMMAND" restore latest --host <host> --target <dir>
# or, for a restore check without loading the env by hand (an agent may not; operator's rules, 2026-12-26):
#   restic-backup.sh --restore <host> <target-dir> <path>...   (the latest snapshot's <path>s into <target-dir>)
# (no mapfile or other bash 4: launchd runs this under macOS /bin/bash 3.2)
set -uo pipefail
MODE=backup
[ "${1:-}" = --restore ] && { MODE=restore; shift; }
HOST="${1:?usage: restic-backup.sh [--restore] <host> <path>... (--restore: <host> <target-dir> <path>...)}"; shift
PATH=/usr/local/bin:/usr/bin:/bin:$PATH
ENVF="${RESTIC_ENV_FILE:-$HOME/.config/homelab-backup/restic.env}"
RESTIC="${RESTIC_BIN:-$(command -v restic || echo "$HOME/bin/restic")}"
VM="${BACKUP_VM_URL:-http://localhost:8428/api/v1/import/prometheus}"
[ -r "$ENVF" ] || { echo "RESTIC FAIL: cannot read $ENVF"; exit 1; }
# Root (the mini's launchd job) keeps its own cache: under `sudo` HOME is the caller's, and the first run on
# 2026-11-29 left root-owned folders in the operator's ~/Library/Caches/restic, so their restic failed on it.
[ "$(id -u)" = 0 ] && export RESTIC_CACHE_DIR="${RESTIC_CACHE_DIR:-$(printf '%s' ~root)/.cache/restic}"
set -a
# shellcheck source=/dev/null
. "$ENVF"
set +a
# restic 0.20 does not read RESTIC_SFTP_COMMAND from the environment: on 2026-11-29 it ran its own ssh, which
# has no pinned known_hosts for the box ("Host key verification failed"). Passed as the option it uses the
# pinned file and the host's key.
R=("$RESTIC" -o "sftp.command=${RESTIC_SFTP_COMMAND:?no RESTIC_SFTP_COMMAND in $ENVF}")

if [ "$MODE" = restore ]; then
  TARGET="${1:?usage: restic-backup.sh --restore <host> <target-dir> <path>...}"; shift
  [ "$#" -gt 0 ] || { echo "RESTIC FAIL: --restore needs at least one path"; exit 2; }
  inc=(); for p in "$@"; do inc+=(--include "$p"); done
  if "${R[@]}" restore latest --host "$HOST" --target "$TARGET" "${inc[@]}" --quiet; then echo "RESTIC RESTORE OK $HOST latest -> $TARGET ($# path(s))"; exit 0
  else echo "RESTIC FAIL restore"; exit 1; fi
fi

paths=()
for p in "$@"; do if [ -e "$p" ]; then paths+=("$p"); else echo "RESTIC skip (missing): $p"; fi; done
[ "${#paths[@]}" -gt 0 ] || { echo "RESTIC FAIL: nothing to back up"; exit 1; }

start=$(date +%s)
out=$("${R[@]}" backup --host "$HOST" --tag nightly --json --quiet "${paths[@]}" 2>&1); rc=$?
sum=$(printf '%s\n' "$out" | grep '"message_type":"summary"' | tail -1)
if [ "$rc" -ne 0 ] || [ -z "$sum" ]; then
  echo "RESTIC FAIL backup (rc=$rc): $(printf '%s\n' "$out" | grep -v '"message_type"' | tail -3 | tr '\n' ' ')"
  exit 1
fi
field() { printf '%s' "$sum" | sed -n "s/.*\"$1\":\\([^,}]*\\).*/\\1/p" | tr -d '"'; }
snap=$(field snapshot_id); files=$(field total_files_processed); bytes=$(field total_bytes_processed); added=$(field data_added)
echo "RESTIC OK $HOST snapshot ${snap:0:8}: ${files:-?} file(s), ${bytes:-?} bytes, ${added:-?} bytes new, $(( $(date +%s) - start )) s"

# retention once a week (ADR-0014 decision 4); a failure here is reported but the backup itself stands
if [ "${RESTIC_PRUNE:-$( [ "$(date +%u)" = 7 ] && echo 1 || echo 0)}" = 1 ]; then
  if "${R[@]}" forget --host "$HOST" --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune --quiet; then echo "RESTIC pruned"
  else echo "RESTIC FAIL forget/prune (the snapshot above is kept)"; fi
fi

printf 'homelab_backup_last_success_timestamp %s\nhomelab_backup_files %s\nhomelab_backup_bytes %s\nhomelab_backup_bytes_added %s\n' \
  "$(date +%s)" "${files:-0}" "${bytes:-0}" "${added:-0}" \
  | curl -s -m 10 --data-binary @- "$VM?extra_label=host=$HOST&extra_label=service=restic-backup&extra_label=environment=operations" || true
