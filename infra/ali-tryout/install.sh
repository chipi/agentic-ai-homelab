#!/usr/bin/env bash
# Set up the Alibaba token plan's models and subagent roles in claude-gw, opencode, pi and, where installed, dsh, Qwen Code, Crush and goose
# on this machine (the X3 or a laptop). It installs no tool.
#   infra/ali-tryout/install.sh [SSH_TARGET [KEY_PATH]]
#     SSH_TARGET  how to reach the mini, as ssh takes it (default homelab-mini); extra ssh options in ALI_SSH_OPTS,
#                 e.g. ALI_SSH_OPTS="-i ~/.ssh/homelab_mini -o IdentitiesOnly=yes" install.sh markodragoljevic@homelab
#     KEY_PATH    the key file on the mini (default ~/ali-tryout-litellm.key of the account ssh logs in as; the
#                 mini's `claude` account has a copy at /Users/claude/ali-tryout-litellm.key)
# Re-run after models.json changes. See README.md.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MINI="${1:-homelab-mini}"
KEYPATH="${2:-~/ali-tryout-litellm.key}"
read -r -a SSHOPTS <<< "${ALI_SSH_OPTS:-}"
BASE="https://litellm.tail6d0ed4.ts.net"
DIR="$HOME/.config/ali-tryout"
mkdir -p "$DIR" "$HOME/.local/bin"
chmod 700 "$DIR"
if [ ! -s "$DIR/litellm.key" ]; then
  # the key never passes through a command line or the terminal: ssh's stdout goes straight to the file
  if ! ( umask 077; ssh ${SSHOPTS[@]+"${SSHOPTS[@]}"} "$MINI" "cat $KEYPATH" > "$DIR/litellm.key" ) || [ ! -s "$DIR/litellm.key" ]; then
    rm -f "$DIR/litellm.key"
    echo "no key from $MINI:$KEYPATH (see README.md, Setup)"
    exit 1
  fi
fi
chmod 600 "$DIR/litellm.key"
python3 "$HERE/configure.py" "$BASE"
if [ -f "$HOME/.local/bin/claude-gw" ] && ! grep -q "ali-tryout" "$HOME/.local/bin/claude-gw"; then
  mv "$HOME/.local/bin/claude-gw" "$HOME/.local/bin/claude-gw-bakeoff"
  echo "the previous claude-gw (coding bake-off models) is now claude-gw-bakeoff"
fi
chmod 755 "$HERE/claude-gw"
ln -sfn "$HERE/claude-gw" "$HOME/.local/bin/claude-gw"  # a symlink, so `git pull` ships launcher changes
for pair in dsh:dsh-ali qwen:qwen-ali goose:goose-ali; do
  if PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin" command -v "${pair%%:*}" > /dev/null; then
    chmod 755 "$HERE/${pair##*:}"
    ln -sfn "$HERE/${pair##*:}" "$HOME/.local/bin/${pair##*:}"
  fi
done
# the header comes from a builtin printf through a pipe, so the key is never in a process's arguments
code=$(curl -s -o /dev/null -w '%{http_code}' -H @<(printf 'Authorization: Bearer %s\n' "$(< "$DIR/litellm.key")") \
  "$BASE/v1/models")
echo "LiteLLM with this key: HTTP $code (200 = ready)"
echo "try: claude-gw | opencode (then /models, provider alibaba) | pi --model alibaba/ali-glm-53 | dsh-ali | qwen-ali | crush | goose-ali (those four where installed)"
