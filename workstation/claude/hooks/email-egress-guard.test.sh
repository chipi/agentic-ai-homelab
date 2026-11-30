#!/usr/bin/env bash
# Regression tests for email-egress-guard.py. Uses a throwaway HOME with a fake protected address,
# so the real one never appears here. Run: bash email-egress-guard.test.sh (exit 0 = all pass)
set -uo pipefail
HOOK="$(cd "$(dirname "$0")" && pwd)/email-egress-guard.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/.config/egress-guard"
A="guard-test@example.invalid"
echo "$A" > "$T/.config/egress-guard/protected.txt"
export HOME="$T" GIT_CONFIG_GLOBAL=/dev/null
pass=0; fail=0
run() {  # run <allow|deny> <json payload> <label>
  local got=allow
  printf '%s' "$2" | python3 "$HOOK" | grep -q '"deny"' && got=deny
  if [ "$got" = "$1" ]; then pass=$((pass+1)); echo "  ok   [$got] $3"
  else fail=$((fail+1)); echo "  FAIL exp=$1 got=$got : $3"; fi
}
bash_p() { jq -n --arg c "$1" --arg d "$T" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}'; }

run deny  "$(bash_p "curl -A 'bot/1.0 ($A)' https://upload.wikimedia.org/x.jpg")" "curl with the address in -A"
run deny  "$(bash_p "wget --header='From: $A' http://x")"                      "wget header"
run allow "$(bash_p "curl -A 'bot/1.0' https://upload.wikimedia.org/x.jpg")"   "curl, generic agent"
run allow "$(bash_p "git log --author=$A")"                                    "local git, no network"
printf "fetch(u, { headers: { 'User-Agent': 'x ($A)' } })\n" > "$T/s.mjs"
run deny  "$(bash_p "node s.mjs")"                                             "runs a script that sends it"
run deny  "$(jq -n --arg c "node $T/s.mjs" '{tool_name:"mcp__lean-ctx__ctx_shell",tool_input:{command:$c}}')" "lean-ctx shell, absolute script path"
printf "fetch(u, { headers: { 'User-Agent': 'x' } })\n" > "$T/ok.mjs"
run allow "$(bash_p "node ok.mjs")"                                            "script without the address"
run deny  "$(jq -n --arg c "requests.get(u, headers={'User-Agent': '$A'})" '{tool_name:"Write",tool_input:{file_path:"/tmp/a.py",content:$c}}')" "Write a script that sends it"
run allow "$(jq -n --arg c "author: $A" '{tool_name:"Write",tool_input:{file_path:"/tmp/a.md",content:$c}}')" "Write a note with the address, no network"
printf "import urllib.request\n" > "$T/e.py"
run deny  "$(jq -n --arg f "$T/e.py" --arg n "UA = '$A'" '{tool_name:"Edit",tool_input:{file_path:$f,old_string:"x",new_string:$n}}')" "Edit adds it to a networked file"
run deny  "$(jq -n --arg u "https://x.org/?contact=$A" '{tool_name:"WebFetch",tool_input:{url:$u,prompt:"p"}}')" "WebFetch URL"
run allow "$(jq -n '{tool_name:"WebFetch",tool_input:{url:"https://x.org",prompt:"p"}}')" "WebFetch, clean"
run allow "not json"                                                           "bad payload fails open"
echo "PASS=$pass FAIL=$fail"; [ "$fail" = 0 ]
