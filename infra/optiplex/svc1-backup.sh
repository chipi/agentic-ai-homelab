#!/bin/bash
# svc-1's nightly backup (ADR-0014, ADR-0016): consistent copies of Outpost's live SQLite stores, then one restic
# snapshot of Outpost's data, its state, its installation file and those copies, through infra/backup/restic-backup.sh
# (which pushes homelab_backup_last_success_timestamp{host="svc-1"} for the homelab-backup-stale alert).
# Runs as marko from svc1-backup.timer; installed by bootstrap.sh svc-1.
set -uo pipefail
DEPLOY=/srv/deploy/agentic-ai-homelab
INST=$HOME/.config/outpost/installation.json
STAGE=$HOME/.cache/svc1-backup
rm -rf "$STAGE" && mkdir -p -m 700 "$STAGE" || { echo "SVC1 BACKUP FAIL: cannot make $STAGE"; exit 1; }
# The Workshop's private catalog is bind-mounted read-write into its container: it holds the operator's own edits.
paths=("$HOME/.config/outpost" "$HOME/Documents/Outpost/catalog")
if [ -r "$INST" ]; then
  read -r DATA STATE < <(python3 -c 'import json,os,sys; d=json.load(open(sys.argv[1])); print(d["data"], os.path.expanduser(d["state"]))' "$INST")
  paths+=("$DATA" "$STATE" "$STAGE")
  # A live SQLite file read mid-write can be torn; the backup API copies a consistent state of it.
  for db in "$DATA/index/index.sqlite" "$DATA/state/control/mission-control.sqlite"; do
    [ -f "$db" ] || { echo "SVC1 BACKUP skip (missing): $db"; continue; }
    python3 -c 'import sqlite3,sys; s=sqlite3.connect(sys.argv[1]); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close(); s.close()' "$db" "$STAGE/$(basename "$db")" \
      || { echo "SVC1 BACKUP FAIL: sqlite copy of $db"; exit 1; }
  done
else
  echo "SVC1 BACKUP skip (no Outpost installation file): $INST"
fi
# Through the mini's Caddy (tag:homelab-svc:443), as optiplex-host.sh and Alloy push; svc-1 has no grant to the raw port.
BACKUP_VM_URL="${BACKUP_VM_URL:-https://vm.tail6d0ed4.ts.net/api/v1/import/prometheus}" \
  exec bash "$DEPLOY/infra/backup/restic-backup.sh" svc-1 "${paths[@]}"
