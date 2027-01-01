#!/bin/bash
# svc-1's nightly backup (ADR-0014, ADR-0016): consistent copies of Outpost's live SQLite stores and dumps of wave 2's
# databases, then one restic snapshot of Outpost's data, its state, its installation file, wave 2's .env files and
# those copies, and Bathys's stage (its database and data without maps/), through infra/backup/restic-backup.sh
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
# ADR-0016 wave 2's services and wave 3's LiteLLM, as the mini's dump-observability-dbs.sh dumped them there: their config databases, flotilla's
# daily store copies, and the stacks' .env files (gitignored, so this is their off-box copy). A container that is not
# running is skipped and named; a dump that errors or comes out empty fails the run.
rc=0
running=$(docker ps --format '{{.Names}}') || { echo "SVC1 BACKUP FAIL: docker unreachable"; exit 1; }
for spec in glitchtip-postgres-1:glitchtip:glitchtip umami-db:umami:umami langfuse-postgres-1:postgres:postgres n8n-db:n8n:n8n litellm-postgres:litellm:litellm; do
  c=${spec%%:*}; rest=${spec#*:}; u=${rest%%:*}; db=${rest##*:}
  if ! grep -qx "$c" <<<"$running"; then echo "SVC1 BACKUP skip (not running): $c"; continue; fi
  out="$STAGE/$c.sql.gz"
  if docker exec "$c" pg_dump -U "$u" "$db" | gzip > "$out" && [ "$(stat -c %s "$out")" -gt 200 ]; then
    echo "SVC1 BACKUP dump $c: $(stat -c %s "$out") bytes"
  else echo "SVC1 BACKUP FAIL: pg_dump $c"; rc=1; fi
done
# flotillad is distroless (no shell): docker cp streams its backup/ directory (flotilla-<day>.db, the last 7) as a tar.
if grep -qx flotillad <<<"$running"; then
  if docker cp flotillad:/var/lib/flotilla/backup - | gzip > "$STAGE/flotillad-backup.tar.gz" && [ "$(stat -c %s "$STAGE/flotillad-backup.tar.gz")" -gt 200 ]; then
    echo "SVC1 BACKUP flotillad store copies: $(stat -c %s "$STAGE/flotillad-backup.tar.gz") bytes"
  else echo "SVC1 BACKUP FAIL: flotillad store copies"; rc=1; fi
else echo "SVC1 BACKUP skip (not running): flotillad"; fi
# delivery's state volume, through its running email container (this job runs as marko, who cannot read
# /var/lib/docker), copied while delivery runs.
if grep -qx delivery-email <<<"$running"; then
  if docker cp delivery-email:/var/lib/delivery - | gzip > "$STAGE/delivery-state.tar.gz" && [ "$(stat -c %s "$STAGE/delivery-state.tar.gz")" -gt 100 ]; then
    echo "SVC1 BACKUP delivery state: $(stat -c %s "$STAGE/delivery-state.tar.gz") bytes"
  else echo "SVC1 BACKUP FAIL: delivery state"; rc=1; fi
else echo "SVC1 BACKUP skip (not running): delivery-email"; fi
# Bathys's stage (operator, 2027-01-01): its live database, dumped through the stage user's rootless engine, and
# data/ocean-v1.1.0 without maps/ (rebuilt from raw). Its files are world-readable, and stage-bathys/setup.sh gives
# marko passage through the home and data folders; the engine needs the stage user, hence sudo -u.
BS=/var/lib/stage-bathys/data/ocean-v1.1.0
if sudo -n -u stage-bathys env HOME=/var/lib/stage-bathys XDG_RUNTIME_DIR=/run/user/994 docker --context svc1-stage-bathys ps --format '{{.Names}}' 2>/dev/null | grep -qx bathys-stage-db-1; then
  if sudo -n -u stage-bathys env HOME=/var/lib/stage-bathys XDG_RUNTIME_DIR=/run/user/994 docker --context svc1-stage-bathys exec bathys-stage-db-1 pg_dump -U bathys bathys_v110 | gzip > "$STAGE/bathys-stage.sql.gz" \
     && [ "$(stat -c %s "$STAGE/bathys-stage.sql.gz")" -gt 200 ]; then
    echo "SVC1 BACKUP dump bathys-stage-db-1 (bathys_v110): $(stat -c %s "$STAGE/bathys-stage.sql.gz") bytes"
  else echo "SVC1 BACKUP FAIL: pg_dump bathys-stage-db-1"; rc=1; fi
else echo "SVC1 BACKUP skip (not running): bathys-stage-db-1"; fi
if [ -d "$BS" ]; then for e in "$BS"/*; do [ "$(basename "$e")" = maps ] || paths+=("$e"); done
else echo "SVC1 BACKUP skip (missing): $BS"; fi
[[ " ${paths[*]} " == *" $STAGE "* ]] || paths+=("$STAGE")
while IFS= read -r e; do paths+=("$e"); done < <(find "$DEPLOY/infra" -name .env -type f)
# delivery (chipi/infra, moved 2026-12-24): its .env here, its state volume (sent-index, ledgers) copied above
for f in "$HOME/n8n/owner.env" "$HOME/umami/.env" "$HOME/.config/second-brain" /work/infra/infra/delivery/.env; do [ -e "$f" ] && paths+=("$f"); done
[ "$rc" = 0 ] || { echo "SVC1 BACKUP FAIL: a wave 2 dump failed; no snapshot taken"; exit 1; }
# Through Caddy's vm name (tag:homelab-svc:443), as optiplex-host.sh and Alloy push.
BACKUP_VM_URL="${BACKUP_VM_URL:-https://vm.tail6d0ed4.ts.net/api/v1/import/prometheus}" \
  exec bash "$DEPLOY/infra/backup/restic-backup.sh" svc-1 "${paths[@]}"
