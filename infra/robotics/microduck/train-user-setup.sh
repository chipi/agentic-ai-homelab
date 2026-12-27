#!/bin/bash
# Once, as an admin on the DGX (sudo), before the first closed training run (docker-compose.yml's header):
# the training user and the folders it may write. Idempotent; it moves and deletes nothing, so existing results,
# checkpoints and the old shared venvs (cache/venv, cache/venv-microduck-nav) stay where they are.
#   sudo bash /home/ops/agentic-ai-homelab/infra/robotics/microduck/train-user-setup.sh
# Undo: userdel robotrain; rm -r /opt/robotics/cache/{microduck_rl,microduck-nav,uv-train}; chgrp -R ops on the
#       logs folders below, then chmod -R g-s on them.
set -euo pipefail
ROOT=${ROBOTICS_ROOT:-/opt/robotics}
UID_=${ROBOTICS_UID:-1101}
[ "$(id -u)" = 0 ] || { echo "SETUP FAIL: run with sudo"; exit 1; }
if ! id robotrain >/dev/null 2>&1; then
  groupadd --system --gid "$UID_" robotrain
  useradd --system --uid "$UID_" --gid robotrain --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin robotrain
fi
for g in sudo docker; do id -nG robotrain | tr ' ' '\n' | grep -qx "$g" && { echo "SETUP FAIL: robotrain is in $g"; exit 1; }; done
install -d -o robotrain -g robotrain -m 755 "$ROOT/cache/uv-train"
for p in microduck_rl microduck-nav; do
  install -d -o robotrain -g robotrain -m 755 "$ROOT/cache/$p" "$ROOT/cache/$p/env" "$ROOT/cache/$p/home"
  if [ -d "$ROOT/$p" ]; then
    # results stay ops's files; robotrain writes new ones through the group (setgid keeps the group on new folders)
    install -d -o ops -g robotrain -m 2775 "$ROOT/$p/logs"
    find "$ROOT/$p/logs" -type d -exec chgrp robotrain {} + -exec chmod g+ws {} +
  fi
done
echo "SETUP PASS: $(id robotrain); $(ls -ld "$ROOT/cache/uv-train" | awk '{print $1, $3, $4}') uv-train"
