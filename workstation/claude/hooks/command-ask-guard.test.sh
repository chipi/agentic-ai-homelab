#!/usr/bin/env bash
# Tests for command-ask-guard.sh: each case feeds a PreToolUse payload and checks ask vs allow.
# Run: bash workstation/claude/hooks/command-ask-guard.test.sh   (exit 1 on any failure)
set -uo pipefail
H="$(cd "$(dirname "$0")" && pwd)/command-ask-guard.sh"
pass=0; fail=0
t() {   # $1 expected (ask|deny|allow), $2 tool, $3 command
    local out got
    out="$(jq -n --arg t "$2" --arg c "$3" '{tool_name:$t, tool_input:{command:$c}}' | bash "$H")"
    got=allow; printf '%s' "$out" | grep -q '"permissionDecision": *"ask"' && got=ask
    printf '%s' "$out" | grep -q '"permissionDecision": *"deny"' && got=deny
    if [ "$got" = "$1" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL want $1 got $got: [$2] $3"; fi
}
# pushes, through both tools, plain and compound. 2026-11-26, operator: "lets allow agents to push to main";
# a push that forces or deletes still asks
t allow Bash                      "git push origin main"
t allow mcp__lean-ctx__ctx_shell  "git push origin main"
t ask   mcp__lean-ctx__ctx_shell  "cd /work/x && git push --force-with-lease"
t allow Bash                      "git -C /work/x push"
t allow Bash                      "git fetch -q origin main && git rebase origin/main && git push origin HEAD:main"
t allow Bash                      "/home/marko/.local/bin/lean-ctx -c 'git push origin HEAD:main 2>&1 | tail -1 && git rev-parse HEAD'"
t ask   Bash                      "git push --force-with-lease origin main"
t ask   Bash                      "git push --force-with-lease origin HEAD:main"
t ask   Bash                      "git push --force-with-lease=main origin release/2"
t ask   Bash                      "git push -uf origin feat/x"
t ask   Bash                      "git push --mirror backup"
t ask   Bash                      "git push --prune origin"
t ask   Bash                      "lean-ctx -c 'git push --force origin main'"
t ask   Bash                      'ssh host "cd r && git push -f origin feat/x"'
t ask   Bash                      'bash -c "git push origin --delete feat/x"'
t allow Bash                      "git status --short"
t allow Bash                      "git log --oneline origin/main..HEAD"
t allow Bash                      "echo 'remember to git-push later'"
t allow Bash                      "grep -n push README.md"
# 2026-11-23, operator: a push of a feature branch needs no go; since 2026-11-26 default branches too
t allow mcp__lean-ctx__ctx_shell  'cd /work/infra/wt-runsteps && git fetch -q origin && git rebase origin/main 2>&1 | tail -1 && git push --force-with-lease origin feat/corpus-migration-run-steps 2>&1 | tail -1'
t allow Bash                      'git push -u origin fix/guard-rm'
t allow Bash                      'git push -q origin HEAD:refs/heads/feat/x'
t allow Bash                      'git -C /work/x push origin chore/harness-v0.8.0'
t allow Bash                      'git push origin'
t allow Bash                      'git push -u origin HEAD'
t allow Bash                      'git push origin master'
t allow Bash                      'git push origin HEAD:refs/heads/main'
t allow Bash                      'git push origin release/1.2'
t ask   Bash                      'git push -f origin feat/x'
t ask   Bash                      'git push --force origin feat/x'
t ask   Bash                      'git push origin +feat/x'
t ask   Bash                      'git push origin :feat/x'
t ask   Bash                      'git push origin --delete feat/x'
t allow Bash                      'git push --all origin'
t allow Bash                      'git push --tags origin'
t allow Bash                      'git push origin feat/x main'
t allow Bash                      'git push origin feat/x && git push origin main'
t allow Bash                      'ssh host "cd r && git push origin feat/x"'
t allow Bash                      $'printf \'git push origin feat/x\\n\' | sh'
# issues
t ask   Bash                      "gh issue create --title x --body y"
t allow Bash                      "gh issue view 87 --repo chipi/x"
t allow Bash                      "gh issue close 172 --reason 'not planned'"
# destructive: docker and terraform still ask; rm -rf and installs left the guard on 2026-11-23 (allowed below)
t allow   Bash                      "rm -rf src/"
t allow   mcp__lean-ctx__ctx_shell  "cd /tmp && rm -fr cache"
t allow   Bash                      "rm -r -f src"
t allow Bash                      "rm build/out.o"
t allow Bash                      "rm -f /tmp/x.json"
t deny  Bash                      "docker system prune -af"
t deny  Bash                      "docker volume prune"
t deny  Bash                      "docker volume rm data"
t deny  Bash                      "docker compose down -v"
t deny  Bash                      "docker compose -p x down --volumes"
t deny  Bash                      "docker compose down"
t allow Bash                      "docker system df"
t ask   Bash                      "terraform apply -auto-approve"
t allow Bash                      "terraform plan"
# installs: no longer the guard's (AGENTS.md section 1 and the agent's judgment)
t allow   Bash                      "pip install humanize"
t allow   mcp__lean-ctx__ctx_shell  "python3 -m pip install requests"
t allow   Bash                      "uv pip install -q --python .venv/bin/python pkg"
t allow   Bash                      "uv add httpx"
t allow   Bash                      "uv tool install harbor"
t allow   Bash                      "npm install -g typescript"
t allow   Bash                      "npm i -g pnpm"
t allow   Bash                      "brew install jq"
t allow Bash                      "npm install"
t allow Bash                      "npm ci"
t allow Bash                      "pip show evaluation-harness"
t allow Bash                      "uv venv .venv"
# 2026-11-22: text that only mentions a guarded command is not a command (the operator saw constant prompts;
# the fleet session's message draft below, which quoted "git push" lines, asked)
t allow Bash                      $'F=/tmp/claude-1000/p/s/scratchpad/msg.txt; cat > $F <<\'EOF\'\n- 6 asks, shape `cd <repo> && git push origin HEAD:main`.\nEOF\npython3 ~/.claude/skills/session-handoff-msg/scripts/lint_msg.py $F'
t allow Bash                      'git commit -m "docs: how to git push safely"'
t allow Bash                      'echo "never run docker volume rm here"'
t allow Bash                      'python3 x.py  # needs: pip install foo'
t allow Bash                      $'cat > x.sh <<\'EOF\'\nrm -rf "$HOME/x"\nEOF'
t allow Bash                      'd=$(mktemp -d); do_work "$d"; rm -rf "$d"'
t allow Bash                      'T="$(mktemp -d)" && trap '\''rm -rf "$T"'\'' EXIT; make -C "$T"'
t allow Bash                      "rm -rf /tmp/claude-$(id -u)/proj/session/scratchpad/egress-test"
t allow Bash                      "rm -rf /private/tmp/claude-$(id -u)/proj/session/scratchpad/x"
# 2026-11-23: running a script file does not run the command's quoted text (this one asked)
t allow Bash                      'cd /tmp/s && sed -i '\''s|^t "#2" .*|t "#2" "$(printf "%s" "$C2" \| grep -v "git push -q -u")"|'\'' cases.sh && bash cases.sh'
t allow Bash                      'grep -n "rm -rf" README.md; bash scripts/check.sh'
t allow Bash                      'bash -lc "git push origin main"'
t allow   Bash                      "sh -ec 'rm -rf /srv/data'"
t allow Bash                      "printf 'git push origin main\\n' | bash"
# 2026-11-23 (operator): a script written by a heredoc and run in the same command is a script file like any
# other, not checked (a test script pushing to a throwaway local repo asked)
t allow Bash                      $'cat > t.sh <<\'EOF\'\nW="$(mktemp -d)"\ntrap \'rm -rf "$W"\' EXIT\ngit push -q origin HEAD:refs/heads/main\nEOF\nbash t.sh; echo EXIT=$?'
t allow Bash                      $'cat > x.sh <<\'EOF\'\nrm -rf build\nEOF\nbash x.sh'
# 2026-11-23: lean-ctx's rewrite `lean-ctx -c '...'` runs its argument: it is checked as the command itself
t allow   Bash                      $'/home/marko/.local/bin/lean-ctx -c \'S=/tmp/x\nrm -rf /work/t/run_steps4 && cp -a a b\''
t allow Bash                      "lean-ctx -c 'git push origin main'"
t allow Bash                      $'{ /home/marko/.local/bin/lean-ctx -c \'cd /w && git push\'\n} && pwd -P >| /home/marko/.cache/claude-tmp/claude-0b4f-cwd'
t deny  Bash                      "lean-ctx -c 'cd /w && sudo -u x sh -c '\\''docker volume rm y'\\'''"
t allow Bash                      "lean-ctx -c 'git push origin main'; echo done"
t allow Bash                      "lean-ctx -c 'git status --short'"
t allow Bash                      $'lean-ctx -c \'git commit -q -F - <<\'\\\'\'EOF\'\\\'\'\nsee the git push docs\nEOF\''
t allow Bash                      "lean-ctx -c 'sed -i '\\''s|git push|x|'\\'' f && bash f'"
# ... and a real one next to or inside text that runs still asks
t allow Bash                      'git commit -m "release" && git push origin main'
t allow Bash                      $'bash <<\'EOF\'\ngit push origin main\nEOF'
t allow   Bash                      $'ssh host \'bash -s\' <<\'EOF\'\nrm -rf ~/data\nEOF'
t allow   Bash                      'bash -c "rm -rf /srv/data"'
t allow Bash                      'ssh homelab "cd repo && git push origin main"'
t deny  Bash                      "sudo -u claude sh -c 'docker volume rm x'"
t allow Bash                      'eval "git push origin main"'
t allow Bash                      'echo "git push origin main" | sh'
t allow   Bash                      'd=$(mktemp -d); rm -rf "$d" "$HOME/data"'
t allow   Bash                      'rm -rf "$d"'
t allow   Bash                      "rm -rf /tmp/claude-$(id -u)/../../home/x"
t allow   Bash                      "rm -rf /tmp/other"
# rm -rf of any target is no longer the guard's (2026-11-23)
t allow Bash                      'cd /work/eval-harness/worktrees/081/harness && rm -rf .build/f3-new; .venv/bin/python scripts/cli.py catalog --out .build/f3-new'
t allow Bash                      'rm -rf build dist node_modules .pytest_cache'
t allow Bash                      'rm -rf ./__pycache__ ./.mypy_cache'
t allow Bash                      $'timeout 60 ssh -i k host \'docker exec db psql -tAc "select 1"; rm -rf /tmp/claude-work/case3 && echo removed\''
t allow   Bash                      $'timeout 60 ssh -i k host \'rm -rf /tmp/case3\''
t allow   Bash                      'rm -rf .'
t allow   Bash                      'rm -rf ./'
t allow   Bash                      'rm -rf build/../src'
t allow   Bash                      'rm -rf build/*'
t allow   Bash                      'rm -rf src build'
t allow   Bash                      'rm -rf ~/build'
t allow   Bash                      'rm -rf /work/proj/build'
t allow   Bash                      'rm -rf .git'
t allow   Bash                      'rm -rf .venv'
t allow   Bash                      'rm -rf /tmp/claude-/x'
t allow Bash                      $'cd hooks && D=$(ssh -i ~/.ssh/k -o IdentitiesOnly=yes me@homelab \'mktemp -d\') && scp -q a b me@homelab:$D/ && timeout 120 ssh me@homelab "cd $D && bash t.sh; rm -rf \\"$D\\""'
t allow Bash                      $'D=$(timeout 30 ssh host mktemp -d); ssh host "rm -rf $D"'
t allow   Bash                      $'D=$(ssh host \'cat /etc/mktemp-list\'); ssh host "rm -rf $D"'
t allow   Bash                      $'D=$(ssh host \'echo /srv\'); ssh host "rm -rf $D"'
t deny  Bash                      'docker compose down -v # cleanup'
# 2026-11-26, operator: the dev engine is throwaway; a down -v or volume rm there needs no go
t allow Bash                      'cd /w/slack-proof && D="docker --context dev"; $D compose -p n8nslackproof -f docker-compose.yml down -v --remove-orphans 2>&1 | tail -2; rm -rf /tmp/sf; for i in 1 2; do bash run.sh; done; $D volume ls | grep n8nslack'
t allow Bash                      'cd /w/slack-proof && docker --context dev compose -p n8nslackproof -f docker-compose.yml down -v --remove-orphans 2>&1 | tail -2; rm -rf /tmp/sf; echo cleaned'
t allow Bash                      'DOCKER_CONTEXT=dev docker compose -p x down -v'
t allow Bash                      'docker --context=dev volume rm proof_data'
t allow mcp__lean-ctx__ctx_shell  'docker --context dev compose -p x down --volumes'
t deny  Bash                      'docker --context dev ps; docker compose down -v'
t ask   Bash                      'docker --context dev ps; docker --context default compose down -v'
t ask   Bash                      'DOCKER_CONTEXT=dev DOCKER_HOST=unix:///var/run/docker.sock docker compose down -v'
t ask   Bash                      'docker --context dev ps && docker -H unix:///var/run/docker.sock volume rm data'
t ask   Bash                      'DOCKER_CONTEXT=devx docker compose down -v'
t ask   Bash                      'docker -H tcp://host:2375 volume rm data'
t ask   Bash                      'docker --context default system prune -af'
t allow Bash                      'docker ps --format x | grep volume'
t allow Bash                      'export DOCKER_CONTEXT=dev; docker compose -p p down -v'
t ask   Bash                      'docker --context dev system prune -af'
# docker that changes state and names no engine: denied (2026-11-26, a session ran `docker run` and
# `docker network create` on the production engine). Prunes and volume rm with a context named still ask.
t deny  Bash                      "docker run --rm alpine true"
t deny  Bash                      "docker network create proof"
t deny  Bash                      "cd /w && docker build -t x ."
t deny  Bash                      "docker compose -f a.yml up -d"
t deny  mcp__lean-ctx__ctx_shell  "docker exec n8n ls"
t deny  Bash                      "docker -l debug run alpine true"
t deny  Bash                      "docker --context dev ps; docker run alpine true"
t deny  Bash                      "docker image rm x"
t allow Bash                      "docker --context dev run --rm alpine true"
t allow Bash                      "docker -c dev run --rm alpine true"
t allow Bash                      "DOCKER_CONTEXT=dev docker run --rm alpine true"
t allow Bash                      "export DOCKER_CONTEXT=dev; docker run --rm alpine true"
t allow Bash                      "docker -H unix:///x run alpine true"
t allow Bash                      "docker --host=tcp://h:2375 run alpine true"
t allow Bash                      "DOCKER_HOST=unix:///x docker network create n"
t allow Bash                      "docker --context dev compose up -d"
t allow Bash                      "docker --context dev compose -f a.yml -p x up -d"
t allow Bash                      "docker --context prod run alpine true"
t allow Bash                      "docker ps -a"
t allow Bash                      "docker images"
t allow Bash                      "docker inspect n8n"
t allow Bash                      "docker logs -f n8n"
t allow Bash                      "docker info"
t allow Bash                      "docker version"
t allow Bash                      "docker context ls"
t allow Bash                      "docker compose ps"
t allow Bash                      "docker compose -f a.yml logs -f"
t allow Bash                      "docker compose config"
t allow Bash                      "docker network ls; docker volume ls"
t allow Bash                      "ssh homelab 'docker exec n8n ls'"
t allow Bash                      "ssh -i k mini 'cd /srv && docker compose up -d'"
t ask   Bash                      "docker --context dev volume prune"
t allow Bash                      "echo 'docker run is closed here'"
# other tools and the escape hatch
t allow Read                      "git push origin main"
out="$(jq -n '{tool_name:"Bash",tool_input:{command:"git push"}}' | COMMAND_ASK_GUARD=off bash "$H")"
[ -z "$out" ] && pass=$((pass+1)) || { fail=$((fail+1)); echo "FAIL escape hatch did not allow"; }
# --force-with-lease naming no branch (2026-11-30, operator: a database session's `cd wt && git push
# --force-with-lease` of a feature branch asked; "I cannot rely that agents will always consistently follow
# the rules"): the branch the checkout pushes is looked up, and only a feature branch goes through
tc() {   # $1 expected, $2 payload cwd, $3 command
    local out got
    out="$(jq -n --arg d "$2" --arg c "$3" '{tool_name:"Bash", cwd:$d, tool_input:{command:$c}}' | bash "$H")"
    got=allow; printf '%s' "$out" | grep -q '"permissionDecision": *"ask"' && got=ask
    if [ "$got" = "$1" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL want $1 got $got: (cwd $2) $3"; fi
}
G="$(mktemp -d)"; trap 'rm -rf "$G"' EXIT
mk() {   # $1 dir, $2 branch: a clone of a bare origin, on $2 with its upstream set
    git init -q --bare "$G/origin.git" 2>/dev/null
    git clone -q "$G/origin.git" "$1" 2>/dev/null
    git -C "$1" -c user.email=t@t -c user.name=t commit -q --allow-empty -m x
    git -C "$1" checkout -q -B "$2"
    git -C "$1" push -q -u origin "$2" 2>/dev/null
}
mk "$G/feat" feat/podcast-module-tables
mk "$G/main" main
mk "$G/rel" release/1.2
mk "$G/matching" feat/y; git -C "$G/matching" config push.default matching
mk "$G/refspec" feat/z; git -C "$G/refspec" config remote.origin.push 'refs/heads/*:refs/heads/main'
mk "$G/detached" feat/d; git -C "$G/detached" checkout -q --detach
mk "$G/upmain" feat/u; git -C "$G/upmain" branch -q -u origin/main 2>/dev/null || { git -C "$G/main" push -q origin main 2>/dev/null; git -C "$G/upmain" fetch -q; git -C "$G/upmain" branch -q -u origin/main; }
tc allow /tmp       "cd $G/feat && git push -q --force-with-lease 2>&1 | tail -1"
tc allow /tmp       "cd $G/feat && git push --force-with-lease origin"
tc allow "$G/feat"  "git push --force-with-lease"
tc allow /tmp       "git -C $G/feat push --force-with-lease"
tc allow "$G"       "cd feat && git push --force-with-lease"
tc ask   /tmp       "cd $G/main && git push --force-with-lease"
tc ask   "$G/main"  "git push --force-with-lease"
tc ask   /tmp       "cd $G/rel && git push --force-with-lease"
tc ask   /tmp       "cd $G/matching && git push --force-with-lease"
tc ask   /tmp       "cd $G/refspec && git push --force-with-lease"
tc ask   /tmp       "cd $G/detached && git push --force-with-lease"
tc ask   /tmp       "cd $G/upmain && git push --force-with-lease"
tc ask   /tmp       "cd $G/nowhere && git push --force-with-lease"
tc ask   "$G/feat"  "cd $G/main && git push --force-with-lease"
tc ask   "$G/main"  "git push --force-with-lease && cd $G/feat"
tc ask   "$G/feat"  "ssh host 'git push --force-with-lease'"
tc ask   "$G/feat"  "git push --force"
echo "command-ask-guard: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
