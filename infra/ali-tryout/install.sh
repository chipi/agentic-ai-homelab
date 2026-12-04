#!/usr/bin/env bash
# Set up the Alibaba token plan's models in claude-gw, opencode and pi on this machine (the X3 or a laptop).
#   infra/ali-tryout/install.sh [MINI_SSH_HOST]     (default homelab-mini; the key is read from the mini over ssh)
# Re-run after models.json changes. See README.md.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MINI="${1:-homelab-mini}"
BASE="https://litellm.tail6d0ed4.ts.net"
DIR="$HOME/.config/ali-tryout"
mkdir -p "$DIR" "$HOME/.local/bin"
chmod 700 "$DIR"
if [ ! -s "$DIR/litellm.key" ]; then
  # the key never passes through a command line or the terminal: ssh's stdout goes straight to the file
  ( umask 077; ssh "$MINI" 'cat ~/ali-tryout-litellm.key' > "$DIR/litellm.key" )
  [ -s "$DIR/litellm.key" ] || { echo "no key from $MINI:~/ali-tryout-litellm.key"; rm -f "$DIR/litellm.key"; exit 1; }
fi
chmod 600 "$DIR/litellm.key"
python3 "$HERE/configure.py" "$BASE"
if [ -f "$HOME/.local/bin/claude-gw" ] && ! grep -q "ali-tryout" "$HOME/.local/bin/claude-gw"; then
  mv "$HOME/.local/bin/claude-gw" "$HOME/.local/bin/claude-gw-bakeoff"
  echo "the previous claude-gw (coding bake-off models) is now claude-gw-bakeoff"
fi
chmod 755 "$HERE/claude-gw"
ln -sfn "$HERE/claude-gw" "$HOME/.local/bin/claude-gw"  # a symlink, so `git pull` ships launcher changes
# the header comes from a builtin printf through a pipe, so the key is never in a process's arguments
code=$(curl -s -o /dev/null -w '%{http_code}' -H @<(printf 'Authorization: Bearer %s\n' "$(< "$DIR/litellm.key")") \
  "$BASE/v1/models")
echo "LiteLLM with this key: HTTP $code (200 = ready)"
echo "try: claude-gw | opencode (then /models, provider alibaba) | pi --model alibaba/ali-glm-53"
