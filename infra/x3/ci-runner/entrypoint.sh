#!/bin/bash
# Inside the runner container: restore the registration from the state volume, or register once
# with the token register.sh left there; then run. Tools a job installs live in the container and
# are gone when it restarts; the work folder is a host folder, emptied at each start (below).
set -euo pipefail
# As PID 1 without a handler this script ignores SIGTERM, so a stop during its setup waited out docker stop's
# 60 s while the runner it then started took a job, and the job was lost at the kill (player-1 and player-4,
# 2026-11-27 19:17Z and 19:23Z, RFC-0011 item 28). run.sh, exec'd at the end, sets its own trap.
trap 'exit 143' TERM INT
# Ubuntu's container images delete every downloaded .deb after an install; GitHub's runner VMs do
# not, and jobs that cache their apt downloads (podcast_scraper's install-ffmpeg) count on them.
rm -f /etc/apt/apt.conf.d/docker-clean
# A job killed mid-run (a restart, the runner lost) leaves its service containers on this runner's
# engine, and the next job's Postgres stopped at "Bind for 0.0.0.0:5432 failed: port is already
# allocated" (player, 2026-11-26). The engine is this runner's alone; everything on it but this
# container is a leftover.
docker ps -a --format '{{.ID}} {{.Names}}' | awk '$2 !~ /^ci-runner-/ {print $1}' | xargs -r docker rm -f -v >/dev/null
docker network ls -q --filter type=custom | xargs -r docker network rm >/dev/null 2>&1 || true
# The disk this runner may hold (operator, 2026-11-27: 10 GB of engine per runner, and 8 GB of downloads, up
# from 5 the same day for kept virtualenvs: Player's runners hold two of 1-1.5 GB beside the models; 16 GB from
# 2026-11-28, operator's go, when all five Player runners sat at 7.3-8.2 GB, under 8 GiB only by pruning, so a
# start could drop the mirror, a venv or a browser that the next job needs again).
# Downloads (ci-runner@.service's cache folder): a tool version, a browser or a package unread for 14 days
# goes, then the least recently read until under 16 GB; relatime keeps read times to the day. The engine:
# untagged images always, build cache unused for 7 days, and an image no job ran for 7 days (Docker records
# no last use; sync.sh notes which images run, every 2 minutes, in $CI_CACHE/.image-seen); over 10 GB
# (layers and build cache), all the build cache, then images least recently used first until under. Each
# start writes the sizes to $CI_CACHE/.sizes, which sync.sh reports.
# CI_CACHE_GB and CI_ENGINE_GB set the two caps on a box with another disk (register.sh writes them into the
# runner's env file from /etc/ci-runner/host.env, infra/optiplex/ci-runner-setup.sh); unset, the X3's 16 and 10.
CACHE_KB=$((${CI_CACHE_GB:-16} * 1024 * 1024)) ENGINE_BYTES=$((${CI_ENGINE_GB:-10} * 1024 * 1024 * 1024))
ci_disk() {   # best effort: a failure here is logged, the job still runs (set -e does not apply in an || list)
  [ -n "${CI_CACHE:-}" ] && [ -d "$CI_CACHE" ] || return 0
  entries() { find "$CI_CACHE/toolcache" -mindepth 2 -maxdepth 2 -type d; find "$CI_CACHE/ms-playwright" -mindepth 1 -maxdepth 1 -type d; find "$CI_CACHE/apt" -maxdepth 1 -name '*.deb'; find "$CI_CACHE" -mindepth 1 -maxdepth 1 \( -name huggingface -o -name npm -o -name pip \) -type d -not -empty; find "$CI_CACHE/venvs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null; find "$CI_CACHE/git" -mindepth 1 -maxdepth 1 -type d 2>/dev/null; }
  # when a file in the entry was last read (unix s); an entry without files is junk and counts as never read
  last_read() { local t; t=$(find "$1" -type f -printf '%A@\n' 2>/dev/null | sort -n | tail -1); t=${t%.*}; echo "${t:-0}"; }
  entries | while read -r e; do [ $(( ($(date +%s) - $(last_read "$e")) / 86400 )) -gt 14 ] && rm -rf "$e"; done
  used=$(du -sk "$CI_CACHE" | cut -f1)
  if [ "$used" -gt "$CACHE_KB" ]; then
    entries | while read -r e; do printf '%s %s\n' "$(last_read "$e")" "$e"; done | sort -n \
      | while read -r _ e; do [ "$used" -le "$CACHE_KB" ] && break; s=$(du -sk "$e" | cut -f1); rm -rf "$e"; used=$((used - s)); done
  fi
  # apt keeps its downloads here (Ubuntu's image deletes them after each install; docker-clean is gone)
  install -d "$CI_CACHE/apt/partial" && rm -rf /var/cache/apt/archives && ln -s "$CI_CACHE/apt" /var/cache/apt/archives
  # venvs/<key>: a job's built virtualenv, kept for the next (Common's python-env on the X3); a job copies it
  # in with a reflink (btrfs: shared extents, seconds for a GB), so what a job installs into its copy stays there.
  # npm/: npm's own download cache (npm_config_cache, ci-runner@.service), so `npm ci` finds its packages on disk;
  # a job then skips setup-node's GitHub cache on the X3 (lighthouse: 78 s restoring 129 MB of it, 2026-11-27).
  # pip/: pip's own cache (PIP_CACHE_DIR), the same for pip: setup-python's GitHub cache restore timed out on
  # player-4 and ran Player's lint job out of its 10 minutes (run 46123702898, 2026-11-28), so Player skips it on the X3.
  # git/<name>.git: a bare mirror a job fetches into and checks out from (Player's public checkout, 230-317 s
  # over the home line against about 19 s on GitHub; Player #64), pruned as one entry. Made here because the
  # job runs as runner and cannot create folders in $CI_CACHE itself ("Permission denied", 2026-11-27).
  install -d "$CI_CACHE/huggingface" "$CI_CACHE/venvs" "$CI_CACHE/npm" "$CI_CACHE/pip" "$CI_CACHE/git"; chown runner:runner "$CI_CACHE/toolcache" "$CI_CACHE/ms-playwright" "$CI_CACHE/huggingface" "$CI_CACHE/venvs" "$CI_CACHE/npm" "$CI_CACHE/pip" "$CI_CACHE/git"
  docker image prune -f >/dev/null 2>&1 || true
  docker builder prune -f --filter until=168h >/dev/null 2>&1 || true
  # Each image's last use: the newer of sync.sh's last sighting of it running ($CI_CACHE/.image-seen) and its
  # pull (LastTagTime). Oldest first; an image a container uses is refused by `docker rmi` and stays.
  by_use() {
    docker image ls -q --no-trunc | sort -u | while read -r id; do
      seen=$(awk -v id="$id" '$1 == id { print $2 }' "$CI_CACHE/.image-seen" 2>/dev/null | tail -1)
      tag=$(date -d "$(docker image inspect -f '{{.Metadata.LastTagTime}}' "$id" 2>/dev/null | cut -d' ' -f1,2)" +%s 2>/dev/null || echo 0)
      echo "$(( ${seen:-0} > tag ? ${seen:-0} : tag )) $id"
    done | sort -n
  }
  engine() { curl -s --unix-socket /var/run/docker.sock http://d/system/df | jq '(.LayersSize // 0) + ([.BuildCache[]?.Size] | add // 0)' 2>/dev/null || echo 0; }
  by_use | while read -r t id; do [ $(( ($(date +%s) - t) / 86400 )) -ge 7 ] && docker rmi "$id" >/dev/null 2>&1; done
  eng=$(engine)
  if [ "${eng:-0}" -gt "$ENGINE_BYTES" ]; then
    echo "engine at $((eng >> 20)) MB, over $((ENGINE_BYTES >> 20)) MB: removing the build cache, then the least recently used images"
    docker builder prune -af >/dev/null 2>&1
    by_use | while read -r _ id; do [ "$(engine)" -le "$ENGINE_BYTES" ] && break; docker rmi "$id" >/dev/null 2>&1; done
    eng=$(engine)
  fi
  printf 'cache_bytes %d\nengine_bytes %d\nmeasured_at %d\n' "$(( $(du -sk "$CI_CACHE" | cut -f1) * 1024 ))" "${eng:-0}" "$(date +%s)" > "$CI_CACHE/.sizes"
}
ci_disk || echo "ci_disk: pruning or measuring the disk failed; the job runs anyway"
# Jobs run as runner (uid 1001, passwordless sudo, in group docker), as on GitHub's VMs: as root, a
# test that makes a folder read-only to provoke a failure saw the write succeed (infra's
# test_install_app_compose, 2026-11-26). Root does only the set-up here.
chgrp docker /var/run/docker.sock && chmod 660 /var/run/docker.sock
AS_RUNNER() { setpriv --reuid=runner --regid=runner --init-groups env HOME=/home/runner USER=runner "$@"; }
cd /home/runner
S=/home/runner/state
for f in .runner .credentials .credentials_rsaparams; do
  if [ -f "$S/$f" ]; then cp "$S/$f" .; fi
done
chown runner:runner /home/runner
if [ ! -f .runner ]; then
  [ -s "$S/token" ] || { echo "not registered: run infra/x3/ci-runner/register.sh"; exit 3; }
  AS_RUNNER ./config.sh --unattended --url "$REPO_URL" --token "$(cat "$S/token")" \
    --name "$RUNNER_NAME" --labels "$RUNNER_LABELS" --work "${RUNNER_WORK:-_work}" --replace --disableupdate
  cp .runner .credentials .credentials_rsaparams "$S/"
  rm -f "$S/token"
fi
# The work folder is a host folder mounted at its own host path: a job's `docker run -v
# <checkout>/file:...` names a path the engine (on the host, outside this container) must find, and
# under the container's /home/runner it found nothing ("mkdir /home/runner: permission denied",
# player's nginx test, 2026-11-26). It outlives the container, so it is emptied here, before the job.
# TMPDIR lives in it too: a job's `mktemp -d` that it then mounts into `docker run` (infra's
# caddy/validate.sh: "open Caddyfile: no such file or directory") must also be a host path.
if [ -n "${RUNNER_WORK:-}" ]; then
  find "$RUNNER_WORK" -mindepth 1 -delete
  chown runner:runner "$RUNNER_WORK"
  sed -i -E 's#"workFolder": *"[^"]*"#"workFolder": "'"$RUNNER_WORK"'"#' .runner
  if [ -n "${TMPDIR:-}" ]; then install -d -m 1777 "$TMPDIR"; fi
  # HOME is the work folder's parent, as on GitHub's VMs (/home/runner/work/<repo>/<repo>): actions/cache
  # stores a path under ~ relative to the workspace (../../../.cache/huggingface), so with HOME elsewhere
  # every such cache restored into a folder that does not exist ("Cannot mkdir", player's 1.2 GB HuggingFace
  # cache, 2026-11-26) and the job downloaded it all again. The folder is the container's own, not the host's.
  JOB_HOME=$(dirname "$RUNNER_WORK")
  chown runner:runner "$JOB_HOME"
fi
# One job per container, as on GitHub's VMs: a job left its API server on its port, or its
# web/.e2e-corpus, and the next job's e2e web server "exited early" (studio main, 2026-11-25). With
# --once the listener takes one job, leaves any later job request for another runner, and exits when
# the job ends; systemd then starts a fresh container (Restart=always). The registration survives in
# the state volume. It replaces a SIGTERM to the listener after the job-completed hook: the listener
# was by then taking the next job, which GitHub lost 10 minutes later ("lost communication with the
# server": player-1 22:39:55Z and player-2 22:57:21Z, 2026-11-26).
# .job-running in the work folder (a host path) tells sync.sh this runner has a job, beside its process
# check. The folder is emptied at every start, so a job killed mid-run leaves no stale marker.
# Job slots (RFC-0011 item 26): every runner of every repo shares $CI_SLOTS (a host folder), so at most
# CI_SLOTS_TOTAL jobs run at once, whatever the runner count. A job takes a free slot (s-<n>) in its started
# hook, by mkdir (atomic on the shared folder), and waits there while none may be taken; the completed hook
# frees it. A repo that already runs a job takes one only while 2 or more are free, so one stays spare for
# another repo's first job: a slot reserved for each repo sat unused while Player's jobs waited up to 636 s
# and ran out of their 10-minute limits (operator, 2026-11-28). Two jobs checking at the same moment can both
# take the last two; the spare is best effort. The cap counts running jobs, not listening runners, so an
# idle runner holds nothing. A job killed before its completed hook leaves its slot
# named for this runner, and this container is the runner's only one, so slots and waits it owns are freed here.
if [ -n "${CI_SLOTS:-}" ] && [ -d "$CI_SLOTS" ]; then
  # wait/ is written by the job's hook, which runs as runner, not as this root
  mkdir -p "$CI_SLOTS/wait" && chmod 1777 "$CI_SLOTS/wait" || true
  for o in "$CI_SLOTS"/*/owner; do
    [ -f "$o" ] && [ "$(cut -d' ' -f1 "$o")" = "$RUNNER_NAME" ] && rm -rf "$(dirname "$o")"
  done
  rm -f "$CI_SLOTS/wait/$RUNNER_NAME"
  # The box in the job log's slot lines: x3 or ci-<n>, the prefix of the runner's name.
  case "$RUNNER_NAME" in ci-[0-9]*-*) box=$(echo "$RUNNER_NAME" | cut -d- -f1-2) ;; *) box=${RUNNER_NAME%%-*} ;; esac
  cat > /tmp/job-slot.sh <<EOF
#!/bin/sh
D="$CI_SLOTS"; me="$RUNNER_NAME"; repo="${REPO_URL##*/}"; mark="${RUNNER_WORK:-/tmp}/.slot"; t0=\$(date +%s); said=0
while :; do
  held=\$(ls -d "\$D"/[rs]-* 2>/dev/null | wc -l)
  mine=\$(cat "\$D"/[rs]-*/owner 2>/dev/null | awk -v r="\$repo" '\$3 == r' | wc -l)
  need=1; [ "\$mine" -gt 0 ] && need=2
  if [ \$(( ${CI_SLOTS_TOTAL:-8} - held )) -ge "\$need" ]; then
    for s in \$(seq -f 's-%g' 1 "${CI_SLOTS_TOTAL:-8}"); do
      if mkdir "\$D/\$s" 2>/dev/null; then
        echo "\$me \$(date +%s) \$repo" > "\$D/\$s/owner"; echo "\$s" > "\$mark"; rm -f "\$D/wait/\$me"
        [ "\$said" = 1 ] && echo "$box: took job slot \$s after \$(( \$(date +%s) - t0 )) s"
        exit 0
      fi
    done
  fi
  [ "\$said" = 1 ] || { echo "$box: no job slot this job may take (${CI_SLOTS_TOTAL:-8} in all, one kept spare for another repo); waiting"; echo "\$t0" > "\$D/wait/\$me"; said=1; }
  sleep 5
done
EOF
fi
printf '#!/bin/sh\nrm -f "%s/.job-running"\n' "${RUNNER_WORK:-/tmp}" > /tmp/job-done.sh
[ -f /tmp/job-slot.sh ] && printf 's=$(cat "%s/.slot" 2>/dev/null) && [ -n "$s" ] && rm -rf "%s/$s"\ntrue\n' "${RUNNER_WORK:-/tmp}" "$CI_SLOTS" >> /tmp/job-done.sh
chmod 755 /tmp/job-done.sh
export ACTIONS_RUNNER_HOOK_JOB_COMPLETED=/tmp/job-done.sh
printf '#!/bin/sh\ntouch "%s/.job-running"\n' "${RUNNER_WORK:-/tmp}" > /tmp/job-start.sh
[ -f /tmp/job-slot.sh ] && { chmod 755 /tmp/job-slot.sh; echo 'exec /tmp/job-slot.sh' >> /tmp/job-start.sh; }
chmod 755 /tmp/job-start.sh
export ACTIONS_RUNNER_HOOK_JOB_STARTED=/tmp/job-start.sh
chown runner:runner .runner .credentials .credentials_rsaparams
exec setpriv --reuid=runner --regid=runner --init-groups env HOME="${JOB_HOME:-/home/runner}" USER=runner ./run.sh --once
