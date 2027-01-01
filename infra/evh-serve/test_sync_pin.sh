#!/bin/sh
# sync.sh's harness pin: a commit passes through; a tag (the eval-data repos pin @v0.9.0 since 2027-01-01) resolves to
# the commit it names, so images stay keyed by commit; no pin stays empty. Resolving a tag asks GitHub (a public repo).
#   ./test_sync_pin.sh      ends PASS or FAIL
HERE="$(cd "$(dirname "$0")" && pwd)"; T="$(mktemp -d "${TMPDIR:-/tmp}/sync-pin.XXXXXX")"; fail=0
check() {
  got="$(sh "$HERE/sync.sh" --pin "$T/$1" 2>/dev/null)"
  if [ "$got" = "$2" ]; then echo "ok   $1 -> ${got:-<empty>}"; else echo "FAIL $1 -> '$got' (want '$2')"; fail=1; fi
}
printf '    "evaluation-harness @ git+https://github.com/chipi/eval-harness@1267fc7b9965fbd84afe7a181914a452dac3ce92#subdirectory=harness",\n' > "$T/commit.toml"
printf '    "evaluation-harness @ git+https://github.com/chipi/eval-harness@v0.9.0#subdirectory=harness",\n' > "$T/tag.toml"
printf '[project]\nname = "x"\n' > "$T/none.toml"
check commit.toml 1267fc7b9965fbd84afe7a181914a452dac3ce92
check tag.toml f379587f0935119012a3fed728e145c3f30c3f7b
check none.toml ""
rm -rf "$T"
if [ "$fail" = 0 ]; then echo PASS; else echo FAIL; exit 1; fi
