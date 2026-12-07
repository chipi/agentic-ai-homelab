#!/usr/bin/env bash
# Tests gpu-mode-swap.sh against stub docker/curl/systemctl/nvidia-smi: no GPU, no containers.
# A "container" is a file; it serves its model once it has been up for its load delay.
#   bash infra/dgx/bin/gpu-mode-swap.test.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWAP="$HERE/gpu-mode-swap.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
FAILS=0
pass() { echo "PASS $*"; }
bad()  { echo "FAIL $*"; FAILS=$((FAILS + 1)); }

export FAKE="$T/fake"
mkdir -p "$FAKE"/{containers,delay,model,ports} "$T/bin" "$T/home"

# stack dir -> container name, port, model
mkstack() {  # <dir name> <container> <port> <model> <load delay s>
    mkdir -p "$T/stacks/$1"
    echo "$2" >"$T/stacks/$1/.svc"
    echo "VLLM_API_KEY=k-$1" >"$T/stacks/$1/.env"
    echo "$2" >>"$FAKE/ports/$3"   # several slots share :8003; curl picks the running one
    echo "$4" >"$FAKE/model/$2"
    echo "$5" >"$FAKE/delay/$2"
}

cat >"$T/bin/docker" <<'EOF'
#!/usr/bin/env bash
C="$FAKE/containers"
case "$1" in
  compose)
    svc="$(cat .svc)"
    echo "compose $2 $svc" >>"$FAKE/calls"
    case "$2" in
      up)   [[ -f "$FAKE/fail-up-$svc" ]] && exit 1
            [[ "$(cut -d' ' -f1 "$C/$svc" 2>/dev/null)" == running ]] || echo "running $(date +%s)" >"$C/$svc" ;;
      down) rm -f "$C/$svc" ;;
    esac ;;
  ps)      for f in "$C"/*; do [[ -f "$f" ]] && [[ "$(cut -d' ' -f1 "$f")" == running ]] && basename "$f"; done; true ;;
  inspect) n="${!#}"; [[ -f "$C/$n" ]] || exit 1; [[ "$2" == -f ]] && cut -d' ' -f1 "$C/$n"; true ;;
  rm)      rm -f "$C/${!#}" ;;
  start)   echo "running $(date +%s)" >"$C/${!#}" ;;
  stop)    rm -f "$C/${!#}" ;;
esac
EOF
cat >"$T/bin/curl" <<'EOF'
#!/usr/bin/env bash
url=""; for a in "$@"; do [[ "$a" == http://* || "$a" == https://* ]] && url="$a"; done
port="$(sed -E 's#^https?://[^:/]+:([0-9]+).*#\1#' <<<"$url")"
[[ "$url" == *-K* ]] && true
cat >/dev/null 2>&1 </dev/stdin &
if [[ "$port" == 11434 ]]; then   # the ollama daemon: answers while "active"
    [[ -f "$FAKE/ollama-active" ]] || exit 7
    case "$url" in */api/ps) echo '{"models":[]}' ;; */api/generate) echo '{"done":true}' ;; esac
    exit 0
fi
name=""
while read -r n; do [[ "$(cut -d' ' -f1 "$FAKE/containers/$n" 2>/dev/null)" == running ]] && { name=$n; break; }; done <"$FAKE/ports/$port" 2>/dev/null
[[ -n "$name" ]] || exit 7
st="$(cat "$FAKE/containers/$name" 2>/dev/null)" || exit 7
[[ "${st%% *}" == running ]] || exit 7
(( $(date +%s) - ${st##* } >= $(cat "$FAKE/delay/$name") )) || exit 22
case "$url" in
  */health)    exit 0 ;;
  */v1/models) printf '{"data":[{"id":"%s"},{"id":"alias"}]}' "$(cat "$FAKE/model/$name")" ;;
esac
EOF
cat >"$T/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >>"$FAKE/calls"
case "$1" in
  is-active) [[ -f "$FAKE/ollama-active" ]] ;;
  stop)      rm -f "$FAKE/ollama-active" ;;
  start|restart) touch "$FAKE/ollama-active" ;;
esac
EOF
printf '#!/usr/bin/env bash\ncase "$*" in *utilization.gpu*) echo 0;; esac\n' >"$T/bin/nvidia-smi"
chmod +x "$T/bin"/*

mkstack prod-vllm vllm-prod-vllm 8003 Model/Prod 2
mkstack translate vllm-translate 8005 google/translategemma-12b-it 3
mkstack vision llama-vision 8006 gemma4:12b 1
mkstack autoresearch vllm-autoresearch 8003 Model/Research 1
mkstack coder vllm-coder-next 9000 Model/Coder 1
# the speech services: containers that answer at once; robotics stops them, every other mode starts them
for s in faster-whisper:8000 pyannote:8001 moss:8004; do echo "${s%%:*}" >"$FAKE/ports/${s##*:}"; echo 0 >"$FAKE/delay/${s%%:*}"; echo speech >"$FAKE/model/${s%%:*}"; done
speech_up() { for s in faster-whisper pyannote moss; do echo "running 0" >"$FAKE/containers/$s"; done; }
vllms() { ls "$FAKE/containers" | grep '^vllm-' | tr '\n' ' '; }

export PATH="$T/bin:$PATH" HOME="$T/home"
export GPU_MODE_DOCKER=docker GPU_MODE_SUDO="" GPU_MODE_STATE_DIR="$T/state" GPU_MODE_DROP_CACHES="$FAKE/drop_caches" GPU_MODE_IDLE_SETTLE=0
export GPU_MODE_PRODVLLM_DIR="$T/stacks/prod-vllm" GPU_MODE_TRANSLATE_DIR="$T/stacks/translate" GPU_MODE_VISION_DIR="$T/stacks/vision"
export GPU_MODE_PRODVLLM_MODEL=Model/Prod GPU_MODE_START_TIMEOUT=40
export GPU_MODE_INFRA_ROOT="$T/none" GPU_MODE_CODER_DIR="$T/stacks/coder" GPU_MODE_RESEARCH_DIR="$T/stacks/autoresearch"

reset() { rm -f "$FAKE"/containers/* "$FAKE/calls" "$FAKE"/fail-up-*; touch "$FAKE/ollama-active"; speech_up; }
lastline() { tail -1 "$T/state/last.log"; }

# 1. ollama -> prod: both stacks serve, exit 0, OK line; ollama stopped and not restarted
reset
out="$("$SWAP" prod 2>&1)"; rc=$?
[[ $rc == 0 && "$(lastline)" == "MODE=prod OK" ]] && pass "prod from cold: exit 0, MODE=prod OK" || bad "prod from cold: rc=$rc last='$(lastline)'"
[[ ! -f "$FAKE/ollama-active" ]] && ! grep -q 'systemctl restart' "$FAKE/calls" \
    && pass "prod: ollama stopped and not restarted" || bad "prod: ollama left running ($(grep systemctl "$FAKE/calls" | tr '\n' ';'))"
grep -q "log: $T/state/swap-" <<<"$out" && pass "caller is told the log path" || bad "no log path in caller output"

# 2. re-run with prod up and translate down: starts only translate
rm -f "$FAKE/containers/vllm-translate" "$FAKE/calls"
"$SWAP" prod >/dev/null 2>&1; rc=$?
ups="$(grep -c 'compose up' "$FAKE/calls")"
[[ $rc == 0 ]] && grep -q 'compose up vllm-translate' "$FAKE/calls" && ! grep -q 'compose up vllm-prod-vllm\|compose down' "$FAKE/calls" \
    && pass "re-run starts only the missing translate (ups=$ups, no downs)" || bad "re-run: rc=$rc calls: $(tr '\n' ';' <"$FAKE/calls")"

# 3. translate never serves the expected model: non-zero with a FAILED line
reset
GPU_MODE_TRANSLATE_MODEL=not/this-model GPU_MODE_START_TIMEOUT=15 "$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 1 && "$(lastline)" == "MODE=prod FAILED: translate not serving"* ]] \
    && pass "wrong translate model: exit 1, '$(lastline | cut -c1-60)…'" || bad "wrong model: rc=$rc last='$(lastline)'"

# 4. translate compose fails: non-zero, FAILED, not the old warn-and-exit-0
reset; touch "$FAKE/fail-up-vllm-translate"
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 1 && "$(lastline)" == "MODE=prod FAILED:"* ]] && pass "translate cannot start: exit 1, FAILED" || bad "compose fail: rc=$rc last='$(lastline)'"

# 5. the caller dies mid-swap: the swap still completes and records OK
reset
"$SWAP" prod >/dev/null 2>&1 &
caller=$!
sleep 3; kill -9 "$caller" 2>/dev/null; wait "$caller" 2>/dev/null
for _ in $(seq 1 30); do grep -q '^MODE=' "$T/state/last.log" && break; sleep 1; done
[[ "$(lastline)" == "MODE=prod OK" ]] && [[ -f "$FAKE/containers/vllm-translate" ]] \
    && pass "caller killed at 3 s: swap finished, MODE=prod OK" || bad "caller killed: last='$(lastline)'"

# 6. a second swap while one runs is refused with exit 4
reset
"$SWAP" prod >/dev/null 2>&1 &
first=$!
sleep 2
"$SWAP" prod >/dev/null 2>&1; rc=$?
wait "$first"
[[ $rc == 4 ]] && pass "concurrent swap refused (exit 4)" || bad "concurrent swap: rc=$rc"

# 7. free leaves no vLLM running; --json prints one result object on stdout
json="$("$SWAP" free --json 2>/dev/null)"; rc=$?
[[ $rc == 0 && -z "$(vllms)" && -f "$FAKE/containers/pyannote" && "$json" == '{"mode":"free","success":true'* ]] \
    && pass "free: no vLLM left, speech untouched, json ok" || bad "free: rc=$rc vllms='$(vllms)' json=$json"

# 8. status never detaches
"$SWAP" status 2>&1 | grep -q 'running detached' && bad "status detached" || pass "status runs inline"

# --- the 2026-11-01 mode design: translate runs only in prod and ollama ---
# 9. prod -> research-vllm: autoresearch serves, translate and prod-vllm down, ollama stopped
reset; "$SWAP" prod >/dev/null 2>&1
"$SWAP" research-vllm >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(vllms)" == "vllm-autoresearch " && ! -f "$FAKE/ollama-active" && "$(lastline)" == "MODE=research-vllm OK" ]] \
    && pass "research-vllm: autoresearch only, translate stopped" || bad "research-vllm: rc=$rc vllms='$(vllms)' last='$(lastline)'"
# 10. the old name still works and lands in the same mode (already there: re-check only)
"$SWAP" research >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(lastline)" == "MODE=research-vllm OK" ]] && pass "'research' is accepted as research-vllm" || bad "research alias: rc=$rc last='$(lastline)'"
# 11. code from prod: coder serves on :9000, translate down
reset; "$SWAP" prod >/dev/null 2>&1
"$SWAP" code >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(vllms)" == "vllm-coder-next " && -f "$FAKE/containers/faster-whisper" ]] \
    && pass "code: coder only, translate stopped, speech untouched" || bad "code: rc=$rc vllms='$(vllms)'"
# 12. research-ollama from prod: no vLLM at all, ollama daemon up, speech untouched
reset; "$SWAP" prod >/dev/null 2>&1
"$SWAP" research-ollama >/dev/null 2>&1; rc=$?
[[ $rc == 0 && -z "$(vllms)" && -f "$FAKE/ollama-active" && -f "$FAKE/containers/pyannote" && "$(lastline)" == "MODE=research-ollama OK" ]] \
    && pass "research-ollama: no vLLM, no translate, ollama up" || bad "research-ollama: rc=$rc vllms='$(vllms)' last='$(lastline)'"
# 13. ollama from free: translate started and serving, ollama up, no :8003 vLLM
reset; rm -f "$FAKE/ollama-active"
"$SWAP" ollama >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(vllms)" == "vllm-translate " && -f "$FAKE/ollama-active" && "$(lastline)" == "MODE=ollama OK" ]] \
    && pass "ollama: translate started, ollama up" || bad "ollama: rc=$rc vllms='$(vllms)' last='$(lastline)'"
# 14. research-ollama -> prod: ollama stopped, prod-vllm + translate serving
"$SWAP" research-ollama >/dev/null 2>&1
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(vllms)" == "vllm-prod-vllm vllm-translate " && ! -f "$FAKE/ollama-active" ]] \
    && pass "research-ollama -> prod: both back, ollama stopped" || bad "back to prod: rc=$rc vllms='$(vllms)'"
# --- robotics: the training checkout is the project the stack's .env names (2026-11-26) ---
mkdir -p "$T/stacks/robotics" "$T/robotics"
echo robotics-train >"$T/stacks/robotics/.svc"
export GPU_MODE_ROBOTICS_DIR="$T/stacks/robotics" GPU_MODE_ROBOTICS_ROOT="$T/robotics"
# 15. .env names microduck-nav, no checkout of it: exit 3 naming that project; nothing stopped or started
reset; "$SWAP" prod >/dev/null 2>&1; rm -f "$FAKE/calls"
mkdir -p "$T/robotics/microduck_rl/.git"
echo 'ROBOTICS_PROJECT=microduck-nav' >"$T/stacks/robotics/.env"
out="$("$SWAP" robotics 2>&1)"; rc=$?
[[ $rc == 3 ]] && grep -q 'no training checkout at .*/microduck-nav' <<<"$out$(cat "$T/state/last.log")" && ! grep -q 'compose' "$FAKE/calls" 2>/dev/null \
    && pass "robotics: missing microduck-nav checkout refused (exit 3), prod untouched" || bad "robotics nav missing: rc=$rc calls=$(tr '\n' ';' <"$FAKE/calls" 2>/dev/null)"
# 16. its checkout present: the training stack runs, no vLLM left
mkdir -p "$T/robotics/microduck-nav/.git"
"$SWAP" robotics >/dev/null 2>&1; rc=$?
[[ $rc == 0 && -z "$(vllms)" && -f "$FAKE/containers/robotics-train" && "$(lastline)" == "MODE=robotics OK" ]] \
    && pass "robotics with microduck-nav: robotics-train up, no vLLM" || bad "robotics nav: rc=$rc vllms='$(vllms)' last='$(lastline)'"
# 17. no ROBOTICS_PROJECT in .env: microduck_rl, as before there were two projects
reset; rm -rf "$T/robotics/microduck-nav"
echo 'ROBOTICS_MAX_RUNTIME=30m' >"$T/stacks/robotics/.env"
"$SWAP" robotics >/dev/null 2>&1; rc=$?
[[ $rc == 0 && -f "$FAKE/containers/robotics-train" && "$(lastline)" == "MODE=robotics OK" ]] \
    && pass "robotics without ROBOTICS_PROJECT: microduck_rl as before" || bad "robotics default: rc=$rc last='$(lastline)'"

# --- robotics stops the speech services and drops the page cache; leaving it starts them (2026-11-30) ---
reset; rm -f "$FAKE/drop_caches"; "$SWAP" prod >/dev/null 2>&1
"$SWAP" robotics >/dev/null 2>&1; rc=$?
[[ $rc == 0 && -f "$FAKE/containers/robotics-train" && ! -f "$FAKE/containers/faster-whisper" && ! -f "$FAKE/containers/pyannote" \
   && ! -f "$FAKE/containers/moss" && "$(cat "$FAKE/drop_caches" 2>/dev/null)" == 3 ]] \
    && pass "robotics: speech services stopped, page cache dropped" || bad "robotics speech: rc=$rc ctrs='$(ls "$FAKE/containers" | tr '\n' ' ')' drop='$(cat "$FAKE/drop_caches" 2>/dev/null)'"
rm -f "$FAKE/containers/robotics-train"   # the job ended by itself: mode free, speech still down
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(vllms)" == "vllm-prod-vllm vllm-translate " && -f "$FAKE/containers/faster-whisper" && -f "$FAKE/containers/pyannote" \
   && -f "$FAKE/containers/moss" && "$(lastline)" == "MODE=prod OK" ]] \
    && pass "robotics -> prod: speech services started again, prod serving" || bad "back from robotics: rc=$rc vllms='$(vllms)' last='$(lastline)'"
stages="$(sed -n 's/^\[gpu-mode\] memory \(.*\): total .*/\1/p' "$T/state/last.log" | tr '\n' ';')"
[[ "$stages" == "idle;idle +0s;speech services up;prod vLLM serving;translate serving;before llama-vision;llama-vision serving;" ]] \
    && pass "leaving robotics logs memory in stages: $stages" || bad "memory stages: '$stages'"
reset; "$SWAP" prod >/dev/null 2>&1
grep -q '\] memory \|starting the speech' "$T/state/last.log" && bad "prod with speech up started them again" || pass "speech up already: no restart, no memory lines"

# --- llama-vision (2026-12-07): started by prod after prod-vllm and translate, down in every other mode ---
# 18. prod from cold: vision up, and its start came after translate's with the page cache dropped before it
reset; rm -f "$FAKE/drop_caches"
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && -f "$FAKE/containers/llama-vision" && "$(cat "$FAKE/drop_caches" 2>/dev/null)" == 3 \
   && "$(grep -n 'compose up' "$FAKE/calls" | sed 's/^[0-9]*:compose up //' | tr '\n' ' ')" == "vllm-prod-vllm vllm-translate llama-vision " ]] \
    && pass "prod: llama-vision started last, page cache dropped first" || bad "prod vision: rc=$rc calls=$(tr '\n' ';' <"$FAKE/calls")"
# 19. re-run with vision down: starts only vision
rm -f "$FAKE/containers/llama-vision" "$FAKE/calls"
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(tr '\n' ';' <"$FAKE/calls")" == "compose up llama-vision;" ]] \
    && pass "prod re-run starts only the missing llama-vision" || bad "vision re-run: rc=$rc calls=$(tr '\n' ';' <"$FAKE/calls")"
# 20. vision never answers /health: prod still OK (the nightly needs prod-vllm and translate;
#     images have a cloud fallback), the warning is logged and the half-started server is taken down
reset; echo 9999 >"$FAKE/delay/llama-vision"
GPU_MODE_VISION_START_TIMEOUT=10 "$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(lastline)" == "MODE=prod OK" ]] && grep -q "llama-vision not answering" "$T/state/last.log" \
    && grep -q "compose down llama-vision" "$FAKE/calls" \
    && pass "llama-vision not healthy: prod exits 0, warns, takes it down" || bad "vision unhealthy: rc=$rc last='$(lastline)'"
echo 1 >"$FAKE/delay/llama-vision"
# 21. vision compose fails: prod still OK, with the warning
reset; touch "$FAKE/fail-up-llama-vision"
"$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && "$(lastline)" == "MODE=prod OK" ]] && grep -q "llama-vision not answering" "$T/state/last.log" \
    && pass "llama-vision cannot start: prod exits 0 with the warning" || bad "vision compose fail: rc=$rc last='$(lastline)'"
# 22. GPU_MODE_VISION_WITH_PROD=0: prod OK without it
reset
GPU_MODE_VISION_WITH_PROD=0 "$SWAP" prod >/dev/null 2>&1; rc=$?
[[ $rc == 0 && ! -f "$FAKE/containers/llama-vision" ]] && pass "VISION_WITH_PROD=0: prod OK, no llama-vision" || bad "vision skipped: rc=$rc"
# 23. every other mode stops it
for m in "research-vllm" "code" "research-ollama" "ollama" "free" "robotics"; do
    reset; "$SWAP" prod >/dev/null 2>&1
    [[ -f "$FAKE/containers/llama-vision" ]] || bad "$m: precondition, prod left no llama-vision"
    "$SWAP" $m >/dev/null 2>&1
    [[ ! -f "$FAKE/containers/llama-vision" ]] && pass "$m: llama-vision stopped" || bad "$m: llama-vision still running"
done
# 24. status reports it
reset; "$SWAP" prod >/dev/null 2>&1
st="$("$SWAP" status 2>&1)"
[[ "$st" == *'llama-vision up on :8006'* ]] && pass "status reports llama-vision up" || bad "status lacks llama-vision: $st"

(( FAILS == 0 )) && echo "ALL PASS" || { echo "$FAILS FAILED"; exit 1; }
