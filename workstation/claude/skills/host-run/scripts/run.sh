#!/usr/bin/env bash
# host-run: run a script FILE on a homelab host — copy it, run it, stream the output, clean up.
#   run.sh <host> <script.sh|script.py> [args...]
# Hosts: homelab (the mini, operator account), homelab-claude, svc-1 (marko@svc-1), dgx (dgx-llm-1), x3 (omarchy), prod (deploy@prod-podcast).
# Exit status is the remote script's. Never pass secrets as args: the script loads them on the host.
set -euo pipefail
[ $# -ge 2 ] || { echo "usage: run.sh <homelab|homelab-claude|svc-1|dgx|x3|prod> <script.sh|script.py> [args...]" >&2; exit 2; }
host=$1; file=$2; shift 2
TMPL=/tmp/host-run.XXXXXX
[ -f "$file" ] || { echo "host-run: no such file: $file" >&2; exit 2; }
case "$host" in
  homelab|mini) SSH=(ssh -i "$HOME/.ssh/homelab_mini" -o IdentitiesOnly=yes markodragoljevic@homelab) ;;
  homelab-claude) SSH=(ssh homelab-claude) ;;
  svc-1|optiplex) SSH=(ssh marko@svc-1) ;;
  dgx|dgx-llm-1) SSH=(ssh markodragoljevic@dgx-llm-1) ;;
  # The X3's /tmp is a small tmpfs with a fixed inode count: its copy goes under the home cache.
  x3|omarchy) SSH=(ssh omarchy); TMPL='"$HOME"/.cache/host-run/host-run.XXXXXX' ;;
  prod|prod-podcast) SSH=(ssh deploy@prod-podcast) ;;
  *) echo "host-run: unknown host '$host'" >&2; exit 2 ;;
esac
SSH+=(-o ConnectTimeout=15 -o BatchMode=yes)
case "$file" in
  *.py) interp=python3 ;;
  *) interp=bash ;;
esac
remote=$("${SSH[@]}" "mkdir -p \"\$HOME\"/.cache/host-run && mktemp $TMPL") || { echo "host-run: cannot reach $host" >&2; exit 3; }
trap '"${SSH[@]}" "rm -f $remote" >/dev/null 2>&1 || true' EXIT
"${SSH[@]}" "cat > $remote && chmod 700 $remote" < "$file"
# PATH: non-interactive shells on the mini lack /usr/local/bin (docker lives there).
args=""; for a in "$@"; do args+=" $(printf '%q' "$a")"; done
set +e
"${SSH[@]}" "PATH=/usr/local/bin:/opt/homebrew/bin:\$PATH $interp $remote$args"
rc=$?
set -e
exit $rc
