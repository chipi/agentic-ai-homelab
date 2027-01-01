#!/bin/sh
# Brings the instance's `next` checkout (not the served `repo` volume) to origin/$BRANCH, then prints what update.sh
# decides on: the commit, the harness pin in pyproject.toml (empty when it has none) and the commit
# the served catalog was built from.
set -eu
# The harness pin in a pyproject.toml, as a commit: a commit pin as written; a tag pin (the eval-data repos pin @v0.9.0
# since 2027-01-01) as the commit it names, asked of GitHub, so each image stays keyed by the commit it holds; none empty.
pin_of() {
  ref="$(sed -nE 's/.*eval-harness@([0-9A-Za-z._+-]+)#.*/\1/p' "$1" 2>/dev/null | head -1)"
  if printf '%s' "$ref" | grep -Eq '^[0-9a-f]{40}$' || [ -z "$ref" ]; then echo "$ref"; return; fi
  # an annotated tag lists its commit as refs/tags/<tag>^{}; a lightweight one only as refs/tags/<tag>
  out="$(git ls-remote https://github.com/chipi/eval-harness "refs/tags/$ref" "refs/tags/$ref^{}")" || return 1
  sha="$(printf '%s\n' "$out" | awk -v t="refs/tags/$ref^{}" '$2==t{print $1}')"
  [ -n "$sha" ] || sha="$(printf '%s\n' "$out" | awk -v t="refs/tags/$ref" '$2==t{print $1}')"
  [ -n "$sha" ] || { echo "no tag $ref in chipi/eval-harness" >&2; return 1; }
  echo "$sha"
}
# ./test_sync_pin.sh calls this alone, with no deploy key and no checkout
[ "${1:-}" = --pin ] && { pin_of "$2"; exit; }
# The deploy key arrives on stdin: the engine runs as another user and cannot read the owner-only key folder.
umask 077; cat > /tmp/deploy_key
export GIT_SSH_COMMAND="ssh -i /tmp/deploy_key -o IdentitiesOnly=yes -o UserKnownHostsFile=/run/known_hosts -o StrictHostKeyChecking=yes"
git config --global --add safe.directory /project
cd /project
# .build is a mount point, so the folder is never empty: init + fetch, not clone.
[ -d .git ] || { git init -q && git remote add origin "$REPO_URL"; }
git fetch -q origin "$BRANCH"
git reset -q --hard "origin/$BRANCH"
echo "SHA=$(git rev-parse HEAD)"
# a tag that does not resolve fails the sync (update.sh prints its reason), not "no pin"
pin="$(pin_of pyproject.toml)" || exit 1
echo "PIN=$pin"
echo "DEPLOYED=$(cat .build/catalog/.deployed 2>/dev/null || true)"
