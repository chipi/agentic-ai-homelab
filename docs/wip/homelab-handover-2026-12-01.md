# Homelab session handover — 2026-12-01

Handover from the homelab owner session that ran 2026-11-27 to 2026-12-01 (session `81df544d…`). It
replaces [the 2026-11-26 handover](homelab-handover-2026-11-26.md) for what is in flight; the standing
punch list is [NEXT_STEPS](NEXT_STEPS.md). Written 2026-12-01 ~10:45Z. Nothing was running then: the
DGX in `prod`, no robotics job queued, no background watch open.

## Standing instructions (operator, 2026-11-30)

- **Robotics lab's DGX requests are run directly**, with no go asked of the operator, and reported
  after ("If Robotics Lab asks you to do something, do it."). The lab gets "up" when a job starts and
  when its folder is copied.
- Pushes need no go (main included); force pushes, branch deletes, destructive and shared-state
  changes still do (`~/.config/AGENTS.md`).

## The DGX and robotics runs

- **How a run goes:** `prepare.sh <project> <sha>` as ops; write the stack's `.env`
  (`/home/ops/agentic-ai-homelab/infra/robotics/microduck/.env`, back it up first); save the checkout's
  `git status` and `git diff HEAD` as `checkout-status.txt` and `checkout-diff.patch` beside the output
  (the lab asks for them; the tree is clean, only untracked `MUJOCO_LOG.TXT` and `logs/`);
  `~/bin/gpu-mode-swap.sh robotics`; then an end script under systemd on the X3
  (`systemd-run --user --unit=<name> --collect ...`).
- **End scripts, X3 `~/.local/share/dgx-runs/`:** `bar-end.sh <step> [<out name>]` for bar-batch
  evaluations (`NOPROD=1` skips the swap when another job follows); `m2ef-end.sh <name> <experiment>
  --prod` for training (copies the newest run folder); `step2b-chain.sh`, this morning's two-job chain,
  as a template. Each waits for `robotics-train` to exit, saves the docker log, copies and checks file
  and byte counts, swaps to prod by 23:05Z at the latest, checks both vLLMs, and writes `STATUS`.
  Outputs: `/work/microduck-nav-runs/`.
- **Robotics mode frees memory (0b7d797, operator 2026-11-30):** it stops faster-whisper, pyannote and
  moss and drops the page cache; every other mode starts them first. Available at a job's start: about
  99-102 GiB (81.5 before). The speech services load their models on the first request, so the first
  transcription after a run is slower. The Hub shows them "off" in robotics; the scrape-down alert
  skips pyannote/moss in robotics and 20 min after. The collectors (alloy, cadvisor, dcgm-exporter)
  keep running (operator: no).
- **Memory the driver holds (85c1b2b):** a swap out of robotics writes `memory <stage>:` lines (idle,
  idle +60 s, speech up, each vLLM serving) to the swap log, and the end scripts copy them into
  `STATUS`. With nothing on the GPU, 5.7 to 9.1 GiB is held that no counter explains (four runs: 7.3,
  5.7, 9.1 after a 2.4 h training, 7.3); it shrinks as programs start, so part of their reported GPU
  memory is drawn from it. It does not fall after 60 s idle. Open: what the driver uses it for;
  NVIDIA's forums do not say.
- **Today's runs, all clean and copied:** step2b_parent (5 arms), M2g training
  (`m2g/2026-12-01_07-37-04`, 9 checkpoints to model_399), step2b_m2g (4 arms). Robotics lab imported
  them and has nothing queued.
- step2 in one process ran out of device memory at its 23rd arm (2026-11-30); bar-batch now runs one
  process per arm unless a plan says `one_process`. The operator skipped the memory probe.

## X3 memory and /tmp (2026-12-01)

- `/tmp` is a RAM tmpfs. Sessions started since 2026-11-19 keep their scratchpads in
  `~/.cache/claude-tmp` (`CLAUDE_CODE_TMPDIR`, 77f3787); older ones still use `/tmp/claude-1000` until
  they restart. **The operator restarts them this afternoon** (`/exit`, `claude --resume`); started
  before 11-19 and holding scratch in `/tmp` at 07:20Z: homelab (this one), closelistening
  database/infra/ingestion/public/player, orrery 0.9.5, eval-harness, fleet-evals, robotics-lab,
  flotilla. Check on the first one that its scratch lands under `~/.cache/claude-tmp/claude-1000/`.
- Cleared today: ingestion ~16 GiB of repo copies (worktrees still needed moved to
  `/work/closelistening/wt-c7059843/`), robotics-lab 6.2 GiB (data moved to
  `/work/scratch-archive/robotics-lab-4fb24ee1/`); stale processes stopped: 5 log tails, robotics'
  `duck_lab.payload` and `nxt-web --fake`, photogrammetry's 7 mock-up `http.server`s on 0.0.0.0
  (restarts bind 127.0.0.1). `/tmp` 31 GiB -> 7.7 GiB, available 19 -> 29 GiB.
- Still large: zram swap (93 GiB of data in 35 GiB), Ollama's `llama-server` (24 GiB GTT, 11 days up,
  serves the LiteLLM assistant), a Vite dev server on :5191 (5 GiB swapped).

## CI runners on the X3

- Image **2.338.2-5** (fa8fdc6) on all 16 runners: Chromium's libraries (Player's lighthouse failed on
  `libnspr4.so`; run 46396602855 attempt 4 green) and apt from `nl.archive.ubuntu.com`.
- **archive.ubuntu.com and security.ubuntu.com time out from this LAN** (the X3 and the mini, ports 80
  and 443; Cloudflare 104.20.28.246 / 172.66.152.176) while other Cloudflare sites and the Dutch
  mirror answer. Cause not found (router, ISP or Cloudflare). Switch the image back when it answers.
- public's install-playwright fixes: #2609 (missing_libs, CI_CACHE skips GitHub's cache), #2715
  cf3678fa (cache path follows PLAYWRIGHT_BROWSERS_PATH). Player gets them at its next public pin.
- command-ask-guard lets a bare `--force-with-lease` of a feature branch through (6e3e52c), rolled
  out to the mini's claude account and the laptop.

## Agent tooling on the machines (2026-12-01)

- **lean-ctx: the X3 runs 3.10.5, the MBP 3.12.9.** 3.12.9 on the X3 crashed every shell with a stack
  overflow (its own updater too); rolled back to the v3.10.5 gnu release (SHA256SUMS checked). The crash
  did not reproduce with throwaway configs; cause unknown. The crashing binary is kept at
  `~/.cache/claude-tmp/claude-1000/lc3105/lean-ctx-3.12.9-crashing`. Repo config (873f9d6):
  `rules_injection = "dedicated"`, `[updates] auto_update = false`, so no machine moves on its own.
- **Auto-compact at 300000 tokens** on the X3, the mini's `claude` account and the MBP (d3bd1dc).
  First reading 2026-12-02 (X3, 12 sessions, 15,377 requests): median 187,000 (was 285,000), p90
  259,000, max 467,000; 8 of 12 sessions still peaked above 300,000, not yet explained (sessions not
  restarted since the change, or compaction firing late). Follow-up on 2026-12-05: re-run
  `python3 docs/wip/ctx_sizes.py 2026-12-01T12:00:00` (main-session context per request), explain the
  peaks over 300,000, count compactions, and look for sessions that compact too often or lose work.
- **subagent-model-guard:** one advisor at a time, ended by SubagentStop, 30 min expiry (06ec379), on
  all three machines.

## flotilla host agents (2026-12-03)

- `x3`, `homelab` (the mini) and `macbook` are installed and connected at flotilla sha-5605d8c; `mini`
  is revoked. The mini's `worker-ops.env` and `flotillad.yaml` now name `homelab`, and fleets b36f09d
  is deployed. The admin token file on the mini must follow any rotate of user `marko`. All of it:
  [`recipes/flotilla-host-agents.md`](../recipes/flotilla-host-agents.md).

## Eval catalogs (evh-serve)

- eval-harness 0.9 (d84bf4c, untagged): robotics-evals (09:44Z), podcast-evals 5df0002 (10:08Z) and
  fleet-evals e139daa (10:07Z) moved today; /mcp says 0.9.0 on podcast and fleet, catalogs answer.
  bakeoff-evals stays on 094aa680 (bake-off paused, PLAN_0.9.0).
- From the mini itself, `curl https://podcast-evals.tail6d0ed4.ts.net/` gets no answer (000) while the
  X3 gets 302; not looked into.

## Waiting

- **Orrery Web Vitals band on the Hub:** after Orrery 0.9.12 deploys. Read Umami `website_event`
  event_type 5 and `session.device`; p75 by device with thresholds.
- **After Player's release deploy:** check that the two cache-warmer statements drop out of the Hub's
  "Slowest SQL". The page-speed run with a cookie and the test account: skipped (operator).
- **Hardware (RFC-0011 B2, RFC-0012):** the operator's purchase; a used tiny i7-12700T for CI and a
  6-core for services, with the spare 2x16 GB SO-DIMMs.
- **Laptop:** restart its Claude sessions for the hook changes; tmux and lean-ctx configs left alone.
- Older, still open: backups steps 4-7 (ADR-0014); a low-credit alert for DeepSeek and Kimi; a
  collector for the dead-call alert.
