# Next steps

The live punch list for this repo: every open item, grouped by where the work happens. Strike an
item when it's done (`- [x] ~~text~~ — *done note (date)*`) and move it to
[Done](#done-paper-trail) at the end; don't delete it. Regrouped on 2026-10-29, when 25 other wip
notes were closed and their open items folded in here
([history 0007](../history/0007-wip-notes-closed.md)). "Checked" dates say when an item's
state was last verified against the live system.

## Where we are (2026-12-19)

Main is at `ff03493` plus this review's commit. What changed since the last refresh (2026-11-23):

- **The X3 runs no models.** Its GPU failed 2026-12-07 (6de62d4); its Ollama left the LiteLLM route
  (`infra/litellm/config.yaml`), so `assistant` is the DGX's vLLM, then the cloud. The X3 still hosts the 16 CI
  runners, the staging engine and the dev sessions. Its GPU decision is open (DGX section).
- **Agent tooling:** lean-ctx 3.12.24 in the governor setup since 2026-12-19 (aeb3fac, db3e6a0): native tools in
  Claude Code, hooks only, inline scripts allowed, 2 h shell timeouts; the MacBook is re-linked to the repo's config.
  The `fable` tier fix is fd9adc7.
- **Docs:** the [observability guide](../observability-guide.md) is published (34f169e); a repo-wide docs review of
  2026-12-19 is fixing stale pages. The 2026-12-12 handover is closed into [history 0013](../history/0013-homelab-handover-closed.md).
- **Fleets live in flotilla.** fleetd was retired 2026-11-16; triage/cycle and triage/writeup are live (writeup v2
  promoted 2026-12-19). flotilla's `bugfix/*` routines exist but have been stopped since 2026-11-16.
- **n8n:** the Google sign-in died 2026-12-04 and the operator declined publishing the OAuth app on 2026-12-07
  (`infra/n8n/README.md`, 7d2fd5f); reconnecting is its own item (X3 assistant section).
- **Hub:** vendor balances are built (edd4658); the live look on the mini is still to do (Small, below).

Open decision for the operator:

- [ ] **Secrets: build [RFC-0007](../rfc/RFC-0007-sops-age-engineering-secrets.md) (sops + age).** Chosen
      2026-10-17 over RFC-0006, never built. Prod design confirmed 2026-12-19 (encrypted files on the mini, pushed
      to chipi/infra's GitHub secrets). Waiting on: the prod session (offline 2026-12-19) to carry out the approved
      gateway-key proposal and the read-only key-list check (RFC-0007 point 3; only the prod session works on
      prod), and the operator's go to install sops + age on the mini (rollout step 1; "install later",
      2026-12-19).

- [ ] **lean-ctx governor: measure it on or after 2027-01-04** (two weeks after the session restarts), with
      `python3 docs/wip/lean_ctx_measure.py --since <restart time>` against the baseline in
      [the usefulness note](lean-ctx-usefulness-2026-12-19.md#re-measurement-yardstick-fixed-2026-12-20-before-any-governor-data);
      needs >=20 main sessions of >=20 tool calls. The MBP the same way, in its own session.

Carried from the 2026-12-12 handover (closed 2026-12-19):

- [ ] **The triage shadow's `GITHUB_READ_TOKEN` is the live write PAT** (open since 2026-12-16, operator: "only (a)
      for now"). `~/signal-fleet/fleet-read.env` on the mini holds the same fine-grained PAT as the live
      `GITHUB_TOKEN` (same sha256, both expire 2027-01-25), so the shadow holds a write-capable token under a read
      name; flotilla's filing code uses it only for GETs. Fix: a separate PAT, Issues read and Metadata read on the
      repos triage files into (now including `closelistening-player`, `-common`, `-studio` and `-integration`),
      swapped into `fleet-read.env` and proven by reads. check: compare the two files' token hashes.
- [ ] **Merge branch `optiplex-provision`** (on origin, unmerged; OptiPlex scripts for ci-1 and svc-1, not yet run on
      a box): merge it in the rollout session ([optiplex-rollout](optiplex-rollout.md)). It had one trivial conflict
      in `infra/README.md` (as of 2026-12-12) and changes the X3's live CI-runner scripts, so not blind.
- [ ] **DGX driver memory:** 5.7-9.1 GiB held with nothing on the GPU, unexplained (`memory <stage>:` lines in the
      swap log). Robotics mode stops the speech services and drops the page cache (0b7d797).
- [ ] **`archive.ubuntu.com` / `security.ubuntu.com` time out from the LAN** (X3 and mini); the CI runner image uses
      `nl.archive.ubuntu.com` (image 2.338.2-5, fa8fdc6). Switch back when they answer. Not re-checked 2026-12-19.
- [ ] **Auto-compact at 300,000 tokens:** the 2026-12-05 follow-up was not done: run
      `python3 docs/wip/ctx_sizes.py 2026-12-01T12:00:00`, explain peaks over 300,000, count compactions. (With
      lean-ctx now hooks-only, the numbers differ from the period the script was written for.)
- [ ] **evh-serve:** from the mini, `podcast-evals.tail6d0ed4.ts.net` answered 000 while the X3 got 302
      (2026-12-12); not looked into.
- [ ] **evh-serve and eval-harness 0.9:** 0.9.0 renames `evh catalog-serve` to `evh catalog serve` and
      `evh mcp --http` to `evh mcp serve --http` (same options); 0.8.3 refuses the new names (eval harness,
      2026-12-26). Change `infra/evh-serve/docker-compose.yml`'s two commands when an instance's `HARNESS_REF`
      moves to 0.9, not before; eval harness says when a project's pin moves.
- [ ] **Waiting on others:** Orrery Web Vitals band on the Hub (after Orrery 0.9.12); Player's cache-warmer
      statements out of "Slowest SQL" (after its release); hardware purchase (RFC-0011 B2, RFC-0012; the OptiPlexes
      arrived 2026-12-07); backups steps 4-7 (below); the dead-call alert's collector (Observability).
- [ ] **Translation:** everything lives in [chipi/translation-service](https://github.com/chipi/translation-service)
      (its PRD roadmap: evaluation as eval-harness goal 3 with a Langfuse trace per job, consistency checks after
      translation, transcripts, then the podcast pipeline moving onto the service). Waiting on traffic: the first FP8
      nightly checked against D42a's figures, and a document over 240 s through Open WebUI's Translate model.

Small:

- [ ] **Hook tests on the laptop**: the Maintenance item "Test secrets-guard.sh on a Mac (bash 3.2)" below.
      (command-ask-guard's tests already pass on the mini's bash 3.2, 2026-11-23.)
- [ ] **Vendor balances on the Hub**: built 2026-11-29 (edd4658); the live look on the mini is not done. Checked against the vendors' docs:
      DeepSeek (`GET /user/balance`) and Kimi (`GET /v1/users/me/balance`) take the API key we hold, so
      `infra/mini-metrics/vendor-balance.py` (run by `openrouter-spend.sh`, keys from `infra/litellm/.env`)
      pushes `vendor_balance_amount` and the Spend tab has a "Direct vendor credit left" card. Z.ai documents no
      balance endpoint; Alibaba's (BSS `QueryAccountBalance`) needs an AccessKey, not our DashScope key, and the
      Qwen aliases are on a token plan with no cash balance. Left: after the next pull on the mini, restart
      `com.homelab.openrouter-spend` and check the card shows both amounts (the keys are not run from the dev
      machine); then decide whether DeepSeek and Kimi get a low-credit alert like OpenRouter's. Table of
      endpoints: `infra/mini-metrics/README.md`.
- [ ] **Which n8n feature calls `api.n8n.io`** (a few times a day, refused by the proxy, left out of the
      refused alert) with diagnostics, version notifications, templates and personalization all off. Low value.

Agent hooks (operator's call after the 2026-11-23 guard reversal):

- [x] **B5** (2026-11-29, installed on the mini the same day): `workstation/claude/hooks/prod-docker-guard.sh`
      denies, on the mini only, a docker command that names no engine and any use of `/var/run/docker.sock`;
      `--context default` stays allowed. Installed for the `claude` account (the one Claude Code runs as on the
      mini; checkout `/Users/claude/projects/agentic-ai-homelab`, pulled to fbc4b87): the hook linked and its one
      PreToolUse entry added by hand (settings.json backed up beside it), not a full `install.sh`. Checked there:
      113 tests passed; `docker ps` denied, `docker --context default ps` allowed. Running sessions get it when
      restarted.
- [ ] **The mini's `claude` account lacks two newer hooks** that `install.sh` would wire:
      session-tmpdir, tmp-sweep, plus `CLAUDE_CODE_TMPDIR` (its dry run, 2026-11-29). Operator's call; then
      `bash workstation/install.sh --dry-run` and the real run as `claude`.
      [The 2026-11 refactor](../recipes/agent-instructions-guide.md#the-2026-11-refactor), section B.
- [ ] **Observability guide: repoint the chipi/infra links** (`docs/observability-guide.md`, prod section) from
      branch `docs/architecture-refresh` to the merged paths once PR #163 lands (batch-3/infra, then main). Infra,
      2026-12-19.
- [ ] **B6**: a Stop hook checking final messages for hedge words and a missing first-word answer.
      Recommendation: skip, or report-only, so it never blocks.

Parked: the provider bake-off (on hold); the operator's thinking on the Sites tab; token use at the
500k auto-compact window (nothing to do unless cost or slowness shows); the older operator decisions below
(chat UI pick, colima downsizing, the RAM install, preference conflicts, mini leftovers).

## Decisions waiting on the operator

### X3 maintenance window (reboot + updates), open, added 2026-11-21, refreshed 2026-12-28 (operator: later)

The "planned for the week of 2026-11-23" date passed with no window; the GPU failed 2026-12-07, so the GPU-memory
step is gone. The rest stands, and now matters more: the X3 hosts the 16 CI runners. Until the window, **no
`docker commit` / `docker build` that writes large new layers on the X3**.

Why: the kernel's fs-verity check refuses corrupted reads of freshly written containerd content-store blobs
("fs-verity ... FILE CORRUPTED!", blocks reading back as zeros or other data; `input/output error` to Docker).
68 such kernel lines on 9 files: 2026-11-06, 11-12, 11-13 (each at a `docker build` session's end) and
11-20/21 (robotics-lab's three `docker commit`s of the same layer). The disk is healthy (operator's checks
2026-11-21: btrfs device stats all 0; NVMe SMART: no critical warning, 0 media errors, 0 error-log entries).
The same block read twice gave two different answers (01:38:44), which points at a read-path fault in the
kernel (btrfs with zstd compression + fs-verity), not the stored data. Not proven. The X3 has run kernel
7.2.5-3-omarchy, containerd 2.3.5 and docker 29.7.2 since they were installed 2026-09-30.

Re-checked 2026-12-28 (#194): still happening, and more often. `journalctl -k --since -14d | grep -c -i
"verity\|FILE CORRUPTED"` = 222: FILE CORRUPTED 164 on 12-21, 40 on 12-24, 3 on 12-25 (last 12-25 14:45, dm-0),
with the CI runners already off, so it is not only CI builds. Still kernel 7.2.5-3-omarchy; `/` is btrfs with
`compress=zstd:3`. The same day the dev engine's build cache and unused images were pruned (operator's go, 147 GB
reclaimed, `/` 86% to 81% used). The operator set the window for later (2026-12-28); the X3's runners come back
on 2027-01-05, so before then is the natural slot. The step-by-step plan: [x3-maintenance-window.md](x3-maintenance-window.md).

- [ ] **In the window, in this order:**
  1. stop or let finish whatever runs on the X3 (CI runners, flotilla's remote containers, Outpost);
  2. system update (`sudo pacman -Syu`: kernel, containerd, docker, btrfs-progs), read what moved;
  3. reboot.
- [ ] **After the reboot:** watch the kernel log for a while. check: `journalctl -k --since "-1 hour" | grep -c
      "FILE CORRUPTED"` = 0. (The planned retry of robotics-lab's `docker commit rl-hostsetup-proof` is moot: the
      operator chose to delete that container, removed 2026-11-28.)
- [ ] **If it comes back:** stop btrfs compressing new containerd writes
      (`sudo btrfs property set /var/lib/containerd compression none`; affects new files only; undo with `zstd`).
      Untested; it fits the pattern. Then a newer kernel, or an upstream report (similar: Red Hat bug 2399898).
- [ ] **Keep fs-verity on** (operator, 2026-11-21): it is what caught every one of these; with it off the same
      reads would land in images silently.

### From the X3 assistant work (RFC-0008), added 2026-11-04

- [ ] **Pick the chat UI: LibreChat or Open WebUI.** The operator tests both (`https://omarchy.tail6d0ed4.ts.net:8443`
      / `:8444`). Evidence so far: H4/H5 39/39 vs 32/39 over three runs; new-errors 6/6 both. Still open, but paused
      as measured: the UIs now run on the DGX-backed `assistant` (the X3 serves no models since 2026-12-07), so the
      H-set numbers above are X3-era; re-measure before deciding. After the pick: a decision record, tear down
      `infra/x3/assistant-ui-eval/` (the operator runs `tailscale serve --https=8443 off` and `8444 off`),
      revoke key `assistant-ui-eval`, set the winner up on the mini (plan phase 6).
- [x] ~~**H6 needs a GitHub read-only token**~~ — *done 2026-11-04: fine-grained, Issues read on the five repos
      the fleet files into (eval-harness and the private humancopilot.eu added to the first list), on the mini as
      `~/assistant-github-readonly.env`; proven 200 on all five, 404 outside, 403 on write.*
- [ ] **Renew the assistant's GitHub token before 2027-02-02 12:13 UTC** (`homelab assistant read-only`; GitHub can
      extend it in place). check: `curl -sI -H "Authorization: Bearer $GITHUB_TOKEN" https://api.github.com/rate_limit | grep -i expiration`
      on the mini, after `set -a; . ~/assistant-github-readonly.env; set +a`.
- [ ] **The evaluation session with eval-harness** (goals G1-G8 in [the X3 chat model reference](../reference/x3-chat-model.md)).
      Paused (2026-12-19): the goals were written for the X3-served assistant; the X3 serves no models, so redefine
      them against the DGX route before running.

- [ ] **Operator-preference conflicts** found when the 2026-07-24 preferences review was closed:
  - `make`: global rule 16 says foreground; podcast_scraper's memory says background
    ("REVERSED 2026-06-09"). Which wins there?
  - AI credit in commits: orrery's memory says never credit Claude or AI; this repo's commits
    carry `Co-Authored-By: Claude`. Orrery-only, or global?
  - Project memories with no global rule (no cheating options, never cut scope, never touch
    sudo or host state, never skip tests or add xfail, no lint weakening, no prod
    self-approve, never suggest dropping models): keep them project-scoped, or promote?
- [ ] **Mini leftovers from the 2026-08-30 pruning:** `org.cindori.AuthHelper` (TRIM
      Enabler/Sensei helper; remove only with a yes) and `~/Library/Application Support/Adobe`
      (1.1 GB of personal Photoshop/Lightroom data; keep or delete).
- [ ] **Smoke-test traffic:** tag the post-deploy Playwright smokes (a user-agent marker in
      podcast_scraper's configs) so edge and log analysis can leave them out; asked 2026-10-29.
- [ ] **Website checks the websites session suggested** (2026-10-29): Adobe's origin 403/429
      trend on airandspacehistory.com, and a probe of Adobe's origin certificate behind
      Cloudflare (valid until 2026-12-08). Cloudflare's own notifications are a dashboard setting.

## Mini (operator picks the window)

- [ ] **colima 8 → 4 vCPU, 20 → 12 GB, and Spotlight off** —
      [the colima resize recipe](../recipes/colima-vcpu-resize.md). **Checked 2026-10-29:**
      still `8 CPUs / 20GiB`, `mdutil` → `Indexing enabled.` The plan predates the dev engine
      (ADR-0009); recheck the 12 GB sizing against it before running.
- [ ] **Install the +32 GB RAM** (2018 mini → 64 GB). **Checked 2026-10-29:** still 32 GB
      (`hw.memsize` 34359738368). Full shutdown and a physical open.
- [ ] **Tailscale exit node on the mini** (NL egress while travelling) —
      [the exit-node recipe](../recipes/tailscale-exit-node-mini.md), not executed. The ACL now
      lives in **chipi/infra** (`tailscale/policy.hujson`, `tailscale-acl.yml`); the mini runs
      the standalone macsys build, which can be an exit node (checked 2026-10-29).
- [x] ~~**Pin the mini's floating images** (found by `infra-drift`, 2026-10-17): Langfuse's
      `clickhouse-server` and `chainguard/minio` run untagged.~~ — *done 2026-10-30 (c983964):
      pinned to the running digests (ClickHouse 26.7.3.19, MinIO RELEASE.2026-07-17), so no
      recreate was needed; `infra-drift` on the mini → `DRIFT: 0 finding(s)`.*
- [ ] **Prove a login-less reboot** since the Tailscale fix (2026-09-10). The 2026-09-08 power
      cut brought containers back in 81 s but left the host off the tailnet for 30 h; the fix
      has not been through a real reboot. check: `last reboot | head -3; tail -20
      /tmp/tailscale-up.log`.
- [ ] **Upgrade lima once [#5420](https://github.com/lima-vm/lima/issues/5420) is released**
      (operator approved the upgrade 2026-10-09). **Checked 2026-10-29:** closed upstream on
      10-27, not in a release yet (latest v2.2.1, v2.3.0-beta.1, both 10-03). Check monthly.
      Caveat: #5420 covers a dead SSH master; the 2026-10-08 break was a wedged one, so confirm
      the fix detects that too. Runbook:
      [colima/lima forwarding recovery](../recipes/colima-lima-forwarding-recovery.md). Related:
      the usernet outbound limit, homelab #118 (needs gvisor-tap-vsock >= 0.9.0; check: `curl -s
      https://raw.githubusercontent.com/lima-vm/lima/<tag>/go.mod | grep gvisor-tap-vsock`).
- [x] ~~**Langfuse MinIO retention not verified.**~~ — *done 2026-11-17: the 30-day expiry works.
      The lifecycle rule is in place (`mc ilm rule ls`: `events/`, 30 days, Enabled); the scanner expires
      (`ilm_ops.DeleteAction` 3,870 in 3 days, `minio_node_ilm_expiry_missed_tasks` 0); a 50-minute listing
      of 129,999 objects (key order, not the whole bucket) found nothing older than 2026-10-18, exactly 30
      days back. `events/` is 9.3 GB, above the README's ~3.6 GB, because writes rose from 5-300 MB a day to
      1.2-1.7 GB a day from 11-15 (the flotilla work's LLM calls; the operator: expected, and it slows down when that work does). At that rate it
      settles near 40-50 GB on the docker VM disk (98 GB, 52 GB free on 11-17). Run `mc` inside
      `langfuse-minio-1` with `MC_HOST_l=http://$MINIO_ROOT_USER:$MINIO_ROOT_PASSWORD@localhost:9000`; a
      recursive listing takes over 50 minutes, so bound it with `timeout`.*
- [ ] **Can the caddy-tailscale auth key be revoked?** Tailscale admin console → Settings →
      Keys. `infra/reverse-proxy/docker-compose.yml` requires `TS_AUTHKEY` to be set either way.
- [ ] **The caddy-tailscale auth key expires 2027-02-12** (made 2026-11-14 for 90 days, after the
      last one expired 2026-11-13 and the new `flotilla` node could not register: "invalid key",
      which failed caddy's whole config and took every node down for about 90 s). Only adding a
      node needs it; enrolled nodes keep their state. Before adding a node after that date, make a
      new key (reusable, `tag:homelab-svc`, pre-approved) into `infra/reverse-proxy/.env` on the
      mini first. check: the key's expiry in the Tailscale console → Settings → Keys.
- [ ] **Renew the fleet GitHub token before 2027-01-25 19:03 UTC** (chipi/podcast_scraper,
      orrery, agentic-ai-homelab, humancopilot.eu, eval-harness; Issues read/write). check: on
      the mini, `curl -sI -H "Authorization: Bearer $GITHUB_TOKEN"
      https://api.github.com/rate_limit | grep -i token-expiration`.

## DGX

State on 2026-10-30, checked: the `ops` checkouts of homelab and chipi-infra are current and
clean (`infra-drift` → `DRIFT: 0`); prod-vllm and translate run from `/home/ops/chipi-infra`;
Ollama 0.40.13 (upgraded 2026-10-30, old binary in `/usr/local/ollama-backup-0.30.10`), its
journal shipped to VictoriaLogs, the `ollama-metrics` sidecar running. On 2026-10-30 the GPU was
in `ollama` mode for eval-harness's runs, due back in `prod` before 22:00Z.

**Rule:** deploy to the DGX by pulling as `ops`, never by copying files in:
`sudo -u ops git -C /home/ops/agentic-ai-homelab pull --ff-only`.

**After any recreate, verify:** the `dgx-status` skill; `~/bin/gpu-mode-swap.sh --mode-only` →
`prod`; the `obs-boot` check (DGX metric freshness); one podcast pipeline call through the
gateway (`proj-podcast-dev`, the DGX model).

- [ ] **Clock cap across a reboot is unproven.** The DGX has not rebooted since 2026-09-18
      (`node_boot_time_seconds`); peak SM clock since then is 2197 MHz, under the 2200 MHz
      cap (checked 2026-10-29 from metrics). Verify after the next reboot:
      `systemctl is-active gpu-clock-cap` and the SM clock under load. Background:
      [the DGX Spark power-off reference](../reference/dgx-spark-hardware-issue.md).
- [ ] **Physical, at the box:** NVIDIA's `dgx-spark-fieldiag` PowerStress (blocked by Secure
      Boot, needs the console) and a repaste / chassis-fan orientation check.
- [ ] **Meter the DGX's power** (smart plug). Home Assistant only meters the house's P1 meter
      today (checked 2026-10-29); a HomeWizard socket on the DGX would make power-off
      forensics possible. Home-automation's call.

## Observability

- [ ] **Research bench, remaining pieces** (bench built 2026-10-30: collectors on the DGX, X3 and
      MacBook, board `research-bench`): run start/end marks on the board from eval-harness's run
      ids; MacBook GPU utilisation (only via root `powermetrics`); a loaded-model metric on the
      MacBook (the `ollama-metrics` sidecar is a container; it does not run Docker). The X3 part is moot: it
      runs no models since 2026-12-07. check:
      `count({instance=~"x3|macbook"})` in VictoriaMetrics, and the board's host selector.
- [x] ~~**Unexplained delivery timeouts, 2026-10-28 16:15–16:30Z**~~ — *not unexplained: homelab
      #118 (opened 10-28 16:36Z) has the cause. lima usernet (gvisor-tap-vsock v0.8.9) admits 10
      half-open outbound connections; home-assistant's retries to old LAN addresses held them, so
      every container's new outbound connection was dropped (delivery to prod and to VictoriaTraces,
      home-assistant's HomeWizard meter 16:19–16:22Z alike). Fix waits for a lima release with
      gvisor-tap-vsock >= 0.9.0 (checked 2026-10-30: v2.2.1 and v2.3.0-beta.1 still pin v0.8.9).*

- [ ] **Telemetry pipeline, remaining steps** —
      [the correlation recipe](../recipes/observability-correlation.md) (its open gaps), issue #99: ADR-0010
      phases B and C (container labels and one relabel per box; phase C 30 days later); #99 §2's
      post-deploy checks; a `run_id` tag on errors raised outside a span.
- [ ] **Dead-call alert** (the per-fleet daily-spend alert, `billing-fleet-day-high`, was added 2026-11-29).
      No metric can show a call that cost money and returned nothing: VictoriaMetrics has no
      LiteLLM failed-request or output-token series (`litellm_model_requests` / `litellm_model_usd`
      are the VPS `prod` box only and count successes), and the mini gateway's spend is not pushed
      at all. Needs a collector that reads the mini LiteLLM's spend log (the hub's Spend tab already
      reads it) and pushes, per key_alias, failed requests and zero-completion-token calls with
      spend over 5 minutes.
- [ ] **GlitchTip's stale `dgx-prod` environment row** (cosmetic). Checked 2026-11-17: `prod` is not
      stale (8 projects, newest issue last seen that day); `dgx-prod` is one row with 0 issues. The API
      lists 44 rows, per-project duplicates of 11 names. How to hide or remove it is not checked. check: `GET /api/0/organizations/homelab/issues/?environment=dgx-prod`.

## X3 assistant (RFC-0008), known gaps (recorded 2026-11-04)

- [x] ~~**A hung X3 costs ~31 s on every call.** LiteLLM's assistant has one deployment, so it never cools down: each
      call waits the 30 s timeout, then fails over (measured 2026-11-03; a stopped X3 fails over in 2.7 s). Options: a
      health check that takes the deployment out, or a shorter connect timeout. (Back from the fleet notes, 2026-12-12.)~~
      — *obsolete 2026-12-19: the X3's Ollama left the route on 2026-12-07 (`infra/litellm/config.yaml`, comment
      above `model_name: assistant`); the same hung-backend cost would apply to the DGX deployment, which is not
      measured.*
- [ ] **The 30 s timeout is short for long answers** (H7 timelines take up to ~90 s in the UIs end to end; a single
      slow generation can hit the timeout and fail over mid-answer). Not measured per call. Reframed 2026-12-19: the
      30 s now applies to the DGX's vLLM deployment (then the cloud), not the X3.
- [ ] **Rebuild-test the Langfuse judge scripts** (`infra/langfuse/judge/`) on a throwaway Langfuse, or after the next
      Langfuse upgrade: the tRPC payloads were last run on 3.225.11.
- [ ] **Re-measure H6** after the open-only count (6a59983; the last run was on the 9-item count), and more rounds of
      H7 (two per UI) and analytics (one per UI). Sets in `infra/x3/assistant-ui-eval/evalsets/`, goals in
      [the X3 chat model reference](../reference/x3-chat-model.md).
- [ ] **Operator: tool calling on the DGX prod vLLM** (needs a prod vLLM restart). Still not enabled.
- [ ] **RFC-0008 step 3, not started:** H2 alert explainer inside Grafana; X4/X5 home status and actions through Home
      Assistant's agent and voice app (the exposed-entity list as the boundary); evaluation through Langfuse evaluators
      on real traces; the briefing keeps its own job and links into each tool. Phase 6: pick the UI, then set it up on
      the mini. Remove the DGX LibreChat leftovers (an anonymous MongoDB volume and 3 images, ~2.7 GB), operator's go.
- [ ] **`status.json` short read** (HTTP/2 stream error) once during its 5-minute rewrite, 2026-11-03.
      Unresolved; the eval runner retries. Theory, unverified: the bind mount sees the rename mid-read.
- [ ] **LibreChat conversation titles invent dates.** Its title model writes a date the conversation does not
      contain.
- [ ] **n8n's "Google account" credential needs reconnecting** (found 2026-12-04). The second brain's docs and
      tasks MCP servers answer, but every Drive and Tasks call fails with "The credential 'Google account' needs
      to be reconnected". This breaks Open WebUI's Chat and the Slack second brain alike. It needs the operator's
      Google sign-in in the n8n editor (`https://n8n.tail6d0ed4.ts.net`).
- [ ] **Close Listening and Orrery MCP in Chat** (operator, 2026-12-04). Both need a token their products issue.
      The player session was asked for a `clp_mcp_` personal token and the orrery session for a durable read-only
      token; Orrery's prod MCP takes only OAuth JWTs today.
- [ ] **Idea: the Hub in the chat** (operator, 2026-12-04, for later). Ask questions about the Hub's data
      directly, as an alternative to Open WebUI or inside it. Today the `assistant` model in Open WebUI reads
      `status.json` and the timeline through the hub's OpenAPI tools; Chat does not.
- [ ] **Idea: the DGX's prod vLLM as the centre of the chat route** (operator, 2026-12-04, long run, after the
      chat bake-off). Prod uses it at night; in the day it is free, and light night use is fine. Converge the X3's
      chat serving onto it, so the X3's memory goes to the dev agents. To evaluate:
      - how many hours a day the DGX is in the mode that serves it (GPU modes change in the day);
      - chat latency under the night batch, and vLLM's priority scheduling for interactive calls;
      - the model: prod runs Qwen3-30B FP4; if the bake-off picks another chat model, prod changes (its own
        eval) or the DGX serves two;
      - the fallback when the DGX is down: an X3 model loaded on demand (not resident), then the cloud;
      - the image reader moving too.
      The bake-off's finalist gets a DGX vLLM arm, so the decision is measured on the runtime it would run on.
- [ ] **A vision model bake-off, after the chat bake-off** (operator, 2026-12-08), as its own research: which
      model and settings read images best for the chat route's `vision` alias, within ~10 GiB beside prod mode
      on the DGX. Today it is gemma4:12b on llama.cpp (`infra/vllm/vision/`), moved off the X3 on 2026-12-08.
      Starting points:
      - the setup research of 2026-12-08: image token budget, thinking off, sampling;
      - a labelled photo set: the first 20 questions are the operator's own photos, kept out of the repo;
      - candidates at that size, such as the Qwen-VL and MiniCPM-V families.
- [ ] **Validate the prod-vllm checkpoint candidates on podcast scenarios, with the eval agent** (operator,
      2026-12-08). The chat bake-off found that prod-vllm's community NVFP4 build of Qwen3-30B-A3B-Instruct-2507
      drops short facts the model knows. Two builds of the same model recovered them on SimpleQA (RFC-0014,
      "The checkpoint test" and "A 4-bit drop-in"):
      - cyankiwi's AWQ 4-bit (`8d3f99e`): NVFP4's size (16.9 GiB), the fastest, but it guesses more;
      - Qwen's official FP8 (`5a5a776`): 29.1 GiB, too big for prod mode beside translate and vision.

      Before any switch, the eval agent runs them against NVFP4 on the pipeline's own tasks (summaries, GI/KG
      extraction, speaker detection), on its eval sets. The switch is the operator's and infra's call, with prod.
      Both checkpoints are already in the DGX's model store.
- [x] ~~**Langfuse setup is not in a repo script**~~ — *done 2026-11-04: the three calls are `infra/langfuse/judge/`,
      explained in its README ("The briefing judge"); two are internal tRPC, fragile across upgrades.*
- [x] ~~**No log rotation** for `~/.local/state/ollama-assistant/ollama.log` on the X3.~~ — *done 2026-11-04 (eb4e57b):
      `x3-host.sh` caps it at 50 MB (copy to `.1`, truncate in place); tested with a writer still appending.*
- [x] ~~**No X3 container inventory**~~ — *done 2026-11-04 (eb4e57b): `x3-host.timer` sends the X3's containers
      through the shared `ctr.py` (6, `box="x3"`) and `service_up{box="x3"}` for the assistant and its collector;
      the hub's X3 pane has service cards (checked in a headless browser) and x3 joins capacity.
      check: `curl -s https://vm.tail6d0ed4.ts.net/api/v1/query --data-urlencode 'query=time()-x3_host_last_push_timestamp'` under 120.*
- [x] ~~**Spend has no local / failover line:** how many `assistant` calls the X3 answered against OpenRouter
      (RFC-0008 lists it; the headers and Langfuse have it, nothing aggregates it).~~ — *done 2026-11-04 (449c7af):
      `status.json` `assistantSpend` and the Spend tab's "Assistant: local or OpenRouter" cards, from LiteLLM's spend
      log per Spend-tab window; 7 days: 491 X3 answers, 31 OpenRouter ($0.0078), 94% local.*

## DGX and hardware, carried from the 2026-12-08 DGX plan (2026-12-12)

- [ ] **Run B:** the X3's own Q4_K_M file on the DGX's `research-ollama`. It stops prod-vllm, translate and vision, so
      it needs a window that ends before the 00:00Z nightly; note the 32768 vs 65536 context difference. Blocked
      (2026-12-19) on the X3 GPU decision below: run B only has a point if the X3 comes back as a model host.
- [ ] **RFC-0014:** add the held-out results, the X3's loss and the X3-vs-DGX comparison; decide on the X3's half-done
      WildBench.
- [ ] **The X3 GPU decision** (failed 2026-12-07; still the operator's call, 2026-12-19): a newer kernel and firmware, a GMKtec warranty claim, or an OCuLink
      eGPU; and whether to persist `nomodeset`.
- [ ] **An ADR for the two OptiPlex 7010s** (roles ci-1 and svc-1; [optiplex-rollout](optiplex-rollout.md)).
- [ ] The `subagent-model-guard` vs opencode question; the laptop's `.omo/` folder.
- [ ] The Postgres anonymous volumes kept on the X3: their owners to check them.
- Lessons from that plan: [GPU mode-swap, "Lessons (2026-12-08)"](../recipes/gpu-mode-swap.md).

## Fleets

Moved out on 2026-11-17 to two fleet notes here; on 2026-12-12 their 34 open fleet and flotilla items moved to
flotilla's own [carry-over backlog](https://github.com/chipi/flotilla/blob/main/docs/wip/homelab-carryover-backlog.md), and the homelab ones came back here (X3 assistant section).

## Moving app pieces out (D-0014)

The infra session writes the plan in chipi/infra and moves nothing before its arc B. When infra
adopts a piece, delete homelab's copy in the same change (dashboards share uids).
- [x] `infra/delivery/` (whole) → chipi/infra (removed here 2026-10-30, PR B).
- [x] `infra/observability/hosts/prod-podcast/` → adopted by chipi/infra, deleted here (PR B).
- [x] ~~Podcast Player, Podcast Operator and Production Infra (host, containers, edge-security)
      dashboards → chipi/infra, an o11y folder.~~ — *done 2026-10-30 (#119 + runbook S3):
      `grafana_sync --tenant o11y` → six UNCHANGED; the three emptied folders deleted.*
- [x] `infra/vllm/prod-vllm`, `translate`, `autoresearch` → chipi/infra `infra/ai/vllm/` (PR B).
- [x] ~~Product-only skills (corpus-migration, prod-batch-chain, prod-deploy, prod-job-progress,
      extraction-rebase, infra-preflight) → chipi/infra; `install.sh` has to keep linking them.~~ —
      *done 2026-10-30 (#119 linking, #123 removal): on the X3 each `~/.claude/skills/<name>` →
      `/work/infra/main/skills/<name>` with a SKILL.md; the mini's claude account done in S6.*
- **The app move is closed** — [history 0008](../history/0008-app-move-and-research-bench.md).

## X3 (operator picks the window; layout codified 2026-10-16)

- [x] **Self-hosted Actions runners, next repos** ([ADR-0015](../adr/ADR-0015-x3-github-actions-runners.md)).
      Done by 2026-11-28: studio, common, player, integration and infra run on 16 X3 runners (infra's deploys,
      backups and drills stay on GitHub-hosted runners: ADR-0015 rule 5, jobs that hold production credentials), with metrics,
      alerts and the Hub's CI tab ([RFC-0011](../rfc/RFC-0011-ci-runner-fleet.md), phase A done 2026-11-29).
      Still open there: ephemeral registration (RFC-0011 open question 5) and the CI box (phase B).

- [ ] **Storage separation window** — move `/work`, `/var/lib/docker`,
      `/var/lib/containerd` into `@work`, `@docker`, `@containerd`
      ([ADR-0011](../adr/ADR-0011-workstation-storage-subvolumes.md)) with the
      [runbook](../recipes/x3-storage-separation.md). **Blocked until:** an emergency
      boot path is confirmed (B); the small encrypted off-machine backup of the
      Orrery and OceanCanvas `.env` variants and Orrery's local overrides exists and
      has been decrypted and compared (C); Orrery's live state (detached HEAD
      `41330dd`, the `/tmp/…/replay-baseline-main` worktree) is landed, preserved or
      stopped by its owner; tmux persistence is installed and loaded, its disposable
      restore test is green, and the final `wb-tmux save` + `verify` pass (runbook F, G).
- [ ] **Later, never automatic:** retire the `*.pre-subvol` safety copies with the
      [retirement procedure](../recipes/x3-storage-safety-copy-retirement.md), after
      its readiness checks and explicit approval.
- [x] **robotics-lab's X3 engine installed** (operator, 2026-11-24; [ADR-0013](../adr/ADR-0013-x3-staging-docker-engine.md),
      [recipe](../recipes/x3-staging-engine.md)), user `robotics` (uid 960). Installed as "prod", renamed
      **staging** the same day (operator: prod comes later, possibly a Hetzner VPS).
- [ ] **The rename on the box** (operator's paste: stop the prod-named units, rename the subvolumes to
      `@docker-staging`/`@robotics-staging`, two fstab lines, setup again), then robotics-lab's cut-over
      (`mission-control/docs/wip/PROD-CUTOVER.md` in robotics-lab, to be renamed). The first `up` builds images,
      so it waits for the maintenance window.
- [ ] **Homelab backups to the Hetzner Storage Box** ([ADR-0014](../adr/ADR-0014-homelab-backups-storage-box.md);
      operator, 2026-11-24: everything to the box, restic, one sub-account per host). Order:
  1. **Done 2026-11-24:** the three sub-accounts exist (chipi/infra #101, infra-apply 45368710732: "1 added, 2 changed,
     0 destroyed"). Usernames are tofu outputs, kept out of this public repo. Hetzner's password rule needs upper,
     lower, digit and a special character, and `-`/`_` count; `openssl rand -base64` can miss the special one.
  2. **Done 2026-11-24, per host:**
     - restic: X3 0.19.1 (pacman, the operator); the mini (`markodragoljevic`) and the DGX (`claude`) run 0.20.0
       in `~/bin`. That is the official release, its SHA256SUMS signature checked against restic's documented key
       `CF8F…D3F7A907` (brew on the mini stops on outdated Command Line Tools).
     - In `~/.config/homelab-backup/` on each host:
       - `id_<host>`: the ed25519 key, installed in that host's jail; the passwords used once were shredded;
       - `known_hosts`: infra's pinned file; all 3 host keys equal to a live scan;
       - `restic.pw`: mode 600;
       - `restic.env`: the repository, the password file, and the sftp command on port 23.
     - Repositories created: x3 `25369932`, mini `93511e8a`, dgx `6ee57114`.
     - **Operator:** copy each `restic.pw` into the password manager; without it a repository cannot be read.
  3. **Done 2026-11-29 (operator's go):** mini: `.env` files and the nightly dumps via restic
     (`infra/backup/restic-backup.sh`, called by `dump-observability-dbs.sh` after the GitHub copy; first snapshot
     `0fdf1081`, 18 files, 485 MiB; `owner.env` restored byte-identical). Alert `homelab-backup-stale` (30 h, per
     host). GitHub Releases keep running until 14 green nights (from 2026-11-30 04:30 local).
     - restic 0.20 ignores `RESTIC_SFTP_COMMAND` in the environment ("Host key verification failed"): the script
       passes it as `-o sftp.command`. The X3's and DGX's `restic.env` need the same when their steps start.
  4. X3: robotics-lab after its cut-over (withdrawn 2026-12-20: Outpost, as it is now named, moves to the OptiPlex `svc-1` instead), from its keep table: `sqlite3 .backup` of `mission-control.sqlite`;
     `state/mission-control`, `state/deploy/*.json` + `state/deploy/robotics-lab/`, `data`, `data-archive`.
     Leave out the Observatory index and its backups, `deploy/trees`. Plus the runbook's `.env` files.
     A system timer as `robotics`.
  5. mini volumes (`n8n_n8n-data`, `backend_grafana-data`, `glitchtip_uploads`, `reverse-proxy_caddy_data`,
     `reverse-proxy_flotilla_hosts_state`); Langfuse ClickHouse `BACKUP` + MinIO mirror.
  6. DGX Open WebUI (`webui.db` via SQLite `.backup`).
  7. Monthly restore test on the mini, with a metric and an alert.
  - Open: why the mini's 2026-11-21 night failed (`OFFSITE FAIL: no files for stamp 20261121-043004`), and whether
    `homelab-backup-offsite-stale` fired (11-20 03:50Z to 11-22 03:46Z is 48 h).
  - Open: the box's usage against 1 TB (asked of infra). Outpost's (robotics-lab's) data is estimated at 5-10 GB/month in batch weeks.
  - X3 tools: `sqlite3` present; `age`/`rclone` only as the operator's mise shims; `restic` absent.
- [ ] **Idea, backlog (operator, 2026-11-24: not now):** take the operator's uid out of the `docker` group,
      as the dev setup tightens. Today any agent can reach root through the system socket (`docker run -v /:/host`),
      so the prod engine's separation stops accidents, not a determined agent (ADR-0013, review finding B1).
      Needs a way for dev work to reach Docker that agents cannot turn into root.

## Maintenance (parallel, not urgent)

- [ ] **Test secrets-guard.sh on a Mac (bash 3.2)** (operator, recorded 2026-11-05). The #141 rewrite
      (d4fcc02) was tested only on the X3's bash 5. It is written to be 3.2-safe (empty arrays
      guarded under `set -u`), but under `set -uo pipefail` an unbound-variable error exits with
      no output, which **allows** the command: a 3.2 slip would turn the guard off silently.
      check: on the Mac, `/bin/bash workstation/claude/hooks/secrets-guard.test.sh` →
      `RESULT: pass=40 fail=0`; also with the bash the Mac's Claude Code hook actually runs
      (`head -1` of the hook is `#!/usr/bin/env bash`, so `env bash --version` there).

- [ ] **Dedup project AGENTS.md files** against the global one (genesis open thread #5):
      podcast_scraper (1,320 lines), orrery (994), chemigram, oceancanvas. Keep only
      project-specific content in each.
- [ ] **Decide a Python standard, then move the mini off 3.9.** Every Python script that runs on the
      mini's host uses macOS's system Python 3.9.6 (Xcode's, `/usr/bin/python3`): the triage
      fleet (flotilla's `signal-fleet/mvp` cycle; fleetd was retired 2026-11-16), hetzner-status, cloudflare-edge, ci-ops-poller,
      the backups, host-run's `.py` scripts. Python 3.9 has been end-of-life since October 2025.
      On 2026-10-30 it broke the dataset builder (3.9's `fromisoformat` rejects 9-digit fractions,
      21bc902). What the rest uses (checked 2026-10-30): podcast_scraper `.python-version`
      3.11.8, CI 3.11.8, containers 3.12, `requires-python >=3.10`; eval-harness 3.11
      everywhere; homelab's delivery container 3.11; DGX system 3.12.3; X3 3.14.7, plus
      3.11.16 via mise. There is **no written standard**: the projects mostly pin and test on
      3.11 while podcast_scraper's containers already run 3.12, and the machines' own Pythons
      (3.9 macOS, 3.12 Ubuntu, 3.14 Arch) are whatever their OS ships.
      **Operator decision first:** which version is the standard, as two numbers: the minimum
      code must support, and the one we run and test on. Candidates: 3.11 (most code tested on
      it today; end of support 2027-10), 3.12 (podcast containers and the DGX already; 2028-10),
      3.13+ (longer, but ML wheels may lag: not checked). Support dates are from memory, not
      verified against python.org. Homelab's suggestion: 3.12.
      Then: write it down (global AGENTS.md); install it on the mini (Homebrew or uv-managed; a
      shared-environment install, so the operator's go first); point the launchd plists,
      flotilla's triage cycle command and host-run at it; run every gate on it before switching. Not checked: the prod box's host Python (prod's lane; its
      apps run in 3.12 containers).

## Deferred (intentional)

These were considered and explicitly NOT extracted, because the honest
reference lives elsewhere:

- **`examples/multi-provider-router/`** — provider abstraction shape.
  The honest reference is `podcast_scraper-FUTURE`'s `cloud_balanced` /
  `cloud_thin` / `cloud_with_dgx_*` provider classes, where the
  abstraction has been beaten on by real work. Genericizing it cleanly
  is more work than the derived value here.
- **Claude Code settings.json template** (`templates/claude-code/`) — 127K of
  operator-specific config (permissions, MCP allowlists, hook commands). Load-bearing
  pieces are documented in
  [`recipes/token-management-lean-ctx-rtk.md`](../recipes/token-management-lean-ctx-rtk.md)
  and [`recipes/chrome-devtools-mcp-agent-loop.md`](../recipes/chrome-devtools-mcp-agent-loop.md).
  Ship a minimum-viable extraction if one becomes viable.

## What's deliberately NOT in scope

Per ADR-0001 — for context if anyone asks why something isn't here.

- Generic "best practices" content not grounded in operator's actual use.
- LangChain / LangGraph / CrewAI orchestration frameworks. The operator
  prefers thin direct API integrations + MCP. If that changes, write an
  ADR.
- Cloud-deployed agentic services (Lambda, Cloud Run, Functions). This
  is a homelab repo.
- **Self-hosted multi-model chat UIs as deploy targets.** Tried in
  genesis, pulled out (see `history/0002-decisions.md` D-0007). Phone
  access to the local vLLM is via Chatbox (OpenAI-compatible client, no
  deploy) — see `agent-harnesses.md`.
- Mobile-native apps (custom iOS / Android dev).

## Done (paper trail)

Struck items, kept verbatim as they were written.

- [x] ~~**Google sign-ins for n8n expire about 2026-11-30.** The OAuth app is in Testing, where a sign-in lasts
      7 days (Docs and Tasks signed early 2026-11-23, Drive re-signed later that day). Either publish the app
      (unverified is fine for the operator's own account; about 5 min in Google's console, then re-sign once),
      or re-sign all three credentials weekly. Until then case 3 stops when they lapse.~~ — *superseded 2026-12-19:
      the sign-in died 2026-12-04 (not on 11-30), and the operator declined publishing the app on 2026-12-07
      (`infra/n8n/README.md`, 7d2fd5f). What is left is the reconnect item in the X3 assistant section.*
- [x] ~~**X3 maintenance window**: the section below (update, GPU memory, reboot). Planned for this week.~~ — *the
      planned week (2026-11-23) passed with no window; the GPU failed 2026-12-07 (6de62d4), which drops the
      GPU-memory step. The update-and-reboot part stays open in "X3 maintenance window", Decisions waiting on the
      operator (2026-12-19).*
- [x] ~~**X3 GPU memory to 128 GB** (plan 0.4, a restart): GTT and `ttm.pages_limit`. Still 62 GiB.~~ — *obsolete
      2026-12-19: the X3's GPU failed 2026-12-07 and it serves no models; the GPU's future is the "X3 GPU decision"
      item (DGX and hardware section).*

- [x] ~~**Case 3 end-to-end test.** Blocked on the operator: set `plumbing.create_tasks` and
      `plumbing.post_decisions` to `propose` on the mini (flotilla UI, or a go to the flotilla session). The
      2026-11-23 run (case-20261123-095622d575) planned 3 follow-ups and 3 decisions, then closed as
      `plan_recorded` because both actions were at `record`; nothing reached n8n or Google. Then: a small edit
      to the test Doc "2026-11-23 homelab weekly sync (test notes)" (a new modifiedTime opens a new case),
      approve it, and watch the n8n callbacks write the Google Tasks and the decisions Doc.~~ — *done
      2026-11-23: both actions at `propose` 12:34Z; the Doc edit opened case-20261123-083d19eb2f (n8n execution
      22, 12:36Z); after the operator's approval n8n execution 23 created 3 tasks in "homelab n8n follow-ups"
      and execution 25 appended the 3 decisions to "homelab n8n decisions"; flotilla's status calls
      (executions 24 and 26) read both back from Google, each written once. flotilla closed the case as
      verified.*
- [x] ~~**Clean up the Google test data** once case 3 has run end to end: one `[test]` task, one `[test]` line
      in the decisions Doc, and the test notes Doc.~~ — *done 2026-11-23 12:52Z by a one-off n8n workflow
      (imported, run once from the CLI, deleted): the `[test]` task deleted, the two `[test]` paragraphs
      removed from the decisions Doc, the test notes Doc moved to the Drive trash (restorable for 30 days;
      no new meeting-hook run followed). Kept: the 3 tasks and the decisions block case 3 wrote.*

- [x] ~~`chmod 0600 /work/orrery/main/.env`~~ — *done; checked 2026-10-29: mode 600.*
- [x] ~~**Triage fleet GitHub token expires 2026-10-27 15:59 UTC**~~ Done 2026-10-27: it lapsed
      (401 on every repo) and the operator regenerated it. Now covers chipi/podcast_scraper, orrery,
      agentic-ai-homelab, humancopilot.eu and eval-harness (all 200, issues listable); **expires
      2027-01-25 19:03 UTC** (`github-authentication-token-expiration`). `filing.REPO_MAP` now
      routes `EVALS` → chipi/eval-harness and `HUMANCOPILOT` / `DEVWHATEVEROPS` → chipi/humancopilot.eu.
- [x] ~~Fill in `infra/observability/.env` with Grafana Cloud creds →
      `docker compose up -d` → verify in Grafana Cloud Explore.~~
      *Done 2026-06-12; all four dashboards (Node, DCGM, vLLM, cAdvisor)
      confirmed live. Recipe (historical, removed 2026-10-02): [observability-boot.md @ 613e465](https://github.com/chipi/agentic-ai-homelab/blob/613e465/docs/recipes/observability-boot.md).*
- [x] ~~Pin the Alloy / DCGM exporter / cAdvisor / ollama-metrics image
      tags after first successful boot (currently `:latest`).~~
      *Done — versions captured after the verified boot.*
- [x] ~~Symlink `infra/dgx/bin/gpu-mode-swap.sh` into `~/bin/` on the DGX
      and verify (`gpu-mode-swap.sh status`).~~ *Superseded:* `~/bin/gpu-mode-swap.sh`
      is a wrapper that runs the `ops` checkout's script as `ops`
      (`/home/ops/agentic-ai-homelab/infra/dgx/bin/gpu-mode-swap.sh`). Checked 2026-10-17.
- [x] ~~**Step 2:** desktop-software pruning per
      `mini-box-pruning.md` (closed 2026-10-29).~~ **Done 2026-08-30**,
      all 12 vendors, ~8.7G freed, health green throughout. Left behind:
      `org.cindori.AuthHelper` (identified as TRIM Enabler/Sensei helper —
      needs an explicit yes) and `~/Library/Application Support/Adobe`
      (1.1G personal Photoshop/Lightroom/DE data — operator call).
- [x] ~~**Skills: the operator's four decisions** from the
      skills usage review (closed 2026-10-29, history 0007)~~ — *all four done 2026-10-17*:
  1. ~~wire the `skill-nudge` hook~~ — *done 2026-10-17 on the laptop and omarchy*;
  2. ~~give `secrets-scan` a script and maybe a push hook~~ — *done a21d0d3; the push hook
     already existed (`secrets-guard.sh`), it now adds gitleaks*;
  3. ~~add an install-drift check to `index.py`~~ — *done 2026-10-17: `index.py --check-install`*;
  4. ~~shrink `homelab-endpoint`~~ — *done 2026-10-17, now a pointer at the handbook*.
  check: `python3 workstation/claude/skills/index.py --check-install` on each machine
- [x] ~~**podcast_scraper DGX converge, the real deploy.**~~ **Not needed (checked 2026-10-17):**
      the #1397 `/dev/shm` guard is already live. pyannote was redeployed on 2026-10-15 13:06 UTC.
      Its `/app/app.py` is byte-identical to podcast_scraper main (md5 `611aefc5…`), and its
      startup log says "sharing strategy: file_system (avoids /dev/shm)". `/dev/shm` holds 16K. The
      converge's other changes (faster-whisper/moss composes) are cosmetic, so it isn't worth a
      window on its own.
- [x] ~~**Decide Ollama:** retire or keep.~~ **Keep** (operator, 2026-10-17). Nothing to do:
      `ollama` mode starts Ollama and its `ollama-metrics` exporter; `prod` mode stops both.
- [x] ~~**Pin `librechat-api`.**~~ **Stays on `:latest`** (operator, 2026-10-17): LibreChat is
      being evaluated, so tracking the newest build is intended.
- [x] ~~*Optional:* align cadvisor v0.52.1 → v0.55.1.~~ **Done 2026-10-17** (77d327c), outside a
      window: a cadvisor recreate only gaps container metrics, so it doesn't interrupt serving.
      A throwaway v0.55.1 on `:18089` first gave identical named series. After the swap, DGX
      container samples reach VictoriaMetrics again (latest 8 s old).
- [x] ~~**2026-08-31+ (any day next week):** verify the docker-prune LaunchAgent
      self-fired Sunday 04:00 on the mini (installed + hand-verified 2026-08-30,
      but the calendar trigger itself has never fired).
      Check: `tail /tmp/docker-prune.log` on the mini shows a `=== docker-prune
      2026-08-31…` header, and the `docker-prune-stale` Grafana alert is still
      inactive. If the run is missing, the dead-man alert fires by ~2026-09-07
      anyway — but check before it has to.~~ **Verified 2026-09-30:** now a system
      LaunchDaemon (since 567bd21); `launchctl print` → `runs = 3`, `last exit code
      = 0` (three Sundays since 09-10); last log header `2026-09-27T02:00:04Z`.
- [x] ~~**After the prod_dgx_full run completes:** apply the widened cadvisor
      keep-list on the DGX. It's already in `infra/observability/config.alloy`
      (PSI, cpu_user/system, scrape_error, and the `container_memory_rss` fix)
      but deliberately NOT deployed — the box was mid-run and changing collection
      mid-measurement would muddy its own data. Deploy is a reload, not a restart:
      copy the file into the ops checkout's config path and
      `docker kill -s HUP alloy`, then confirm `container_pressure_io_waiting_seconds_total{instance="dgx-llm-1",name!=""}`
      returns series. PSI is directly relevant to #1886 co-tenancy.
      *Optional, low priority:* align the DGX cadvisor pin v0.52.1 → v0.55.1. It is
      NOT affected by the containerd-snapshotter bug (it uses overlay2 with a real
      layerdb), so this is consistency only — validate with a throwaway container
      on a spare port first, as the podcast agent did on prod.~~ **Found applied
      2026-09-30:** `count(container_pressure_io_waiting_seconds_total{instance="dgx-llm-1",name!=""})`
      → 12 series. The optional cadvisor v0.52.1 → v0.55.1 alignment was not checked.
- [x] ~~**2026-09-15+ (first data older than 30d):** verify the Langfuse 30-day
      caps actually delete. Set 2026-08-30; nothing was old enough to delete yet,
      so neither has been observed working end-to-end.
      (a) ClickHouse: `select toDate(min(timestamp)) from traces` should stop
      going further back than 30d. (b) MinIO: `mc ls lf/langfuse/events` oldest
      object <30d. Details + commands: [`infra/langfuse/README.md`](https://github.com/chipi/agentic-ai-homelab/blob/main/infra/langfuse/README.md).~~
      **Verified 2026-09-30 (ClickHouse):** oldest `traces` and `observations` are both
      2026-08-31 = today − 30 d; the worker logs `[Data Retention] Deleted ClickHouse
      and S3 data older than 30 days` daily at 03:15. **MinIO not verified:** listing
      `events/agents` inside `langfuse-minio-1` returned nothing, although the directory
      exists — use `mc ls` with credentials to confirm the oldest object.
- [x] ~~**~2026-09-27 (a month out):** colima datadisk regrowth check —
      `sudo du -sh /private/var/_dockerhost/.colima/_lima/_disks/colima/datadisk`
      on the mini. Was 23G after the 2026-08-30 trim (19G live data); if it's
      drifting far above ~30G, the weekly `fstrim -av` isn't holding and the
      job needs a look.~~ **Checked 2026-09-30 — the trim holds:** the 09-27 run
      trimmed 76 GiB and logged `datadisk allocated: 22G`. The file then regrew to 52G
      in three days of image churn, while the guest used 25G (`df` in the VM).
      Sawtooth: weekly growth, reclaimed each Sunday. Read the size *after* a Sunday
      run, not mid-week.
- [x] ~~**~2026-09-13:** check the two handed-off podcast_scraper issues moved:
      [#1877](https://github.com/chipi/podcast_scraper/issues/1877) (prod-ops-health
      cron → on-VPS systemd timer) and
      [#1879](https://github.com/chipi/podcast_scraper/issues/1879) (63 batched
      signal-fleet proposals, 18 families). If untouched, ping/reassign.
      **Overdue — checked 2026-09-30:** both OPEN, last updated 2026-08-30 (untouched
      for a month). Operator call: ping, reassign, or close.~~ **Resolved 2026-10-17:**
  - #1879 closed as dormant: none of its themes in the last 30 days of logs. Its 63 proposals
    are archived in `~/signal-fleet/queue/archive/1879-dormant-2026-10-17/`.
  - #1877 is still valid, and is handed to the prod session: the GitHub cron runs 4–7 h late,
    though every run succeeds.
- [x] ~~**Versioning scheme** decision.~~ **Decided 2026-06-13:** HEAD is
      the source of truth + README "Status" line carries the meaningful
      label. Drop lightweight `git tag`s at the moments
      `docs/history/<arc>.md` already marks as significant
      (`v0.1-genesis`, `v0.2-four-pillars-real`, …) — bookmarks, not
      releases. First tag lands once v0.1 is stable; not yet. Revisit if
      the repo gains external consumers who need pinning.
- [x] ~~**Trim the obsolete 9443 ACL grant** (PR #1662), superseded by the
      caddy-tailscale plugin. `docs/wip/mac-mini-headless-server.md:302`. Minor
      tailnet hygiene (unnecessary open-port grant).~~ **Done** (checked 2026-10-17): podcast_scraper
      `tailscale/policy.hujson` mentions :9443 only in a comment saying it was removed.
- [x] ~~**Land the uncommitted mini changes** (need push approval):
      `infra/reverse-proxy/` (Caddy stack, on mini + local, not committed) and the
      `infra/homelab-home/docker-compose.yml` tailnet-port edit.
      `docs/wip/mac-mini-headless-server.md:29-31`.~~ **Done** (checked 2026-10-17): the mini's
      checkout has no uncommitted files, and `infra/reverse-proxy/` is in the repo.
