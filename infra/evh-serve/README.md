# evh-serve: the eval projects' catalogs and MCP servers on the tailnet

Each eval project gets a live catalog with the run inspector, and an MCP server agents can use to
explore its runs and plan the next evals. Both run on `svc-1` (since 2026-12-23,
[ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md) wave 1; the mini before), are reachable on the
tailnet only, and read the project's default branch, which is pulled every 5 minutes (operator, 2026-11-24; this
replaces the static, deploy-on-demand `infra/fleet-evals` of 2026-11-05).

**`podcast-evals` is still served from the mini**, and is down there: since 2026-12-21 its catalog neither builds nor
renders (`evh catalog`: `OSError: [Errno 36] File name too long`, a scorer id `imported:<a sentence>` read as a path).
The fix is with eval and eval harness; `svc-1` retries it every 5 minutes, and its Caddy route moves when a build
passes there.

| Instance | Project (private) | Catalog | MCP |
|---|---|---|---|
| `fleet-evals` | chipi/fleet-eval-data | https://fleet-evals.tail6d0ed4.ts.net | `…/mcp` |
| `podcast-evals` | chipi/podcast-scraper-eval-data | https://podcast-evals.tail6d0ed4.ts.net | `…/mcp` |
| `bakeoff-evals` | chipi/harness-bakeoff | https://bakeoff-evals.tail6d0ed4.ts.net | `…/mcp` |
| `robotics-evals` | chipi/robotics-evals | https://robotics-evals.tail6d0ed4.ts.net | `…/mcp` |

An agent adds a project's MCP server once, on any tailnet machine:

```bash
claude mcp add --scope user --transport http evh-fleet   https://fleet-evals.tail6d0ed4.ts.net/mcp
claude mcp add --scope user --transport http evh-podcast https://podcast-evals.tail6d0ed4.ts.net/mcp
claude mcp add --scope user --transport http evh-bakeoff https://bakeoff-evals.tail6d0ed4.ts.net/mcp
claude mcp add --scope user --transport http evh-robotics https://robotics-evals.tail6d0ed4.ts.net/mcp
```

The **Workbench** is not served here: evh keeps it and the write API on the machine that runs it,
never behind a proxy. Run it in a checkout (`evh catalog-serve` on the X3), where its writes can be
committed.

## How it works

| Piece | What it does |
|---|---|
| `instances/<name>.env` | one per project: tailnet host, repository, branch, catalog options; `HARNESS_REF` only for a project with no pin in its `pyproject.toml` |
| `sync` (`sync.sh`, `alpine/git`) | brings the `next` checkout volume to `origin/<branch>` with the instance's read-only deploy key, passed on stdin (colima's engine cannot read the owner-only key folder); GitHub's host keys are pinned in `github_known_hosts` (from `gh api meta`) |
| `local/evh-serve:<ref>` | `python:3.12-slim` plus the harness at the pinned commit; built when a pin is new |
| `catalog-build` | builds the catalog pages into the build volume when the commit moved, and swaps them in only when the build passed (no network) |
| `catalog` | `evh catalog-serve --behind-proxy <host>` (0.9: `evh catalog serve`): the pages and the run inspector, which reads the data live |
| `mcp` | `evh mcp --http --allowed-host <host> --path /mcp` (0.9: `evh mcp serve --http`) |
| harness 0.9 | update.sh asks the image which names it takes (`evh catalog-serve --help`, else `evh catalog serve --help`; not `evh --version`, since untagged 0.9.0 builds before the rename still take the old names) and picks them per instance (0.9.0 renamed `catalog` to `catalog build` too), so both run side by side. On 0.9 it first runs `evh migrate --check`: a project still at data format 7 gets FAIL, and its previous catalog keeps serving. The project migrates its own repo with the migration and the pin move in **one commit** (`evh migrate`, then commit both, push): a server that pulls the repo breaks between two commits in either order |
| `next` and the swap | sync fetches into a second checkout (`next`); the pin, the command names, the migrate check and the catalog build all run there, and only then does `swap` move the served checkout (`repo`, which catalog and mcp read live) to that commit. A commit that fails any step never reaches the running servers (loop test, 2026-12-27) |
| `update.sh` | all of the above, per instance; one line each: `OK`, `UP TO DATE` or `FAIL` |
| `com.homelab.evh-serve.plist` | runs `update.sh` every 5 minutes; log `/tmp/evh-serve.log` |
| Caddy (`infra/reverse-proxy`) | one tailnet node per instance; `/mcp` to the MCP server, the rest to the catalog |

**The checkout is a Docker volume, not a folder on the host.** Through colima's mount on the mini a full read of
fleet-eval-data took 25 s, against 0.9 s from a volume (2026-11-24); the inspector and MCP read it on
every request.

**On `svc-1`, a front publishes them** (`docker-compose.front.yml`, added when `EVH_EXTRA_COMPOSE` names it): an
nginx container on the internal network and a bridge network, publishing catalog and mcp on `svc-1`'s tailnet
address, ports `CATALOG_PORT` and `MCP_PORT` from `instances/<name>.env` (18010-18017), where the mini's Caddy
proxies. catalog and mcp stay on the internal network only. `EVH_WORKERS=8` caps the harness's prefetch workers,
which it otherwise sizes by the host's CPUs: 20 on `svc-1` overran the 512 MB limit.

**The guard.** evh 0.8.0 offers `study-ask` and `study-tell` to every non-public MCP server; they write,
and `study-tell` can run a trial. `--public` would drop them, but also the item text and outputs this is
for. Until eval-harness 0.8.2 adds a flag that drops only those two, the containers are the guard:

- the checkout is mounted read-only in `catalog` and `mcp`;
- no model key is in any environment, and `EVAL_MAX_COST_USD=0`;
- the instance's network is `internal`, with the front (on `svc-1`; Caddy on the mini) its only other member:
  nothing reaches LiteLLM, the DGX or the internet.

The licensed QMSum text under podcast's `records/materialized/` is gitignored, so a clone never has it.

## Install (once, on `svc-1`)

1. A read-only deploy key per instance in `/home/marko/.config/evh-serve/<name>_deploy_key` (mode 600). The four
   were made on the mini (2026-11-24 for the first three, 2026-11-27 for robotics-evals) and copied to `svc-1` on
   2026-12-23. A new one:
   ```bash
   ssh-keygen -q -t ed25519 -N "" -C "evh-serve <name> (read-only)" -f ~/.config/evh-serve/<name>_deploy_key
   gh api repos/chipi/<repo>/keys -f title="evh-serve (read-only)" -f key="$(cat ~/.config/evh-serve/<name>_deploy_key.pub)" -F read_only=true
   ```
2. `sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/bootstrap.sh svc-1` links `evh-serve.service` and
   `evh-serve.timer` (every 5 minutes) and starts them; the first run builds each harness image and catalog.
3. In `infra/reverse-proxy/Caddyfile`, the instance's site proxies `/mcp*` to `100.108.94.75:<MCP_PORT>` and the
   rest to `100.108.94.75:<CATALOG_PORT>`; reload Caddy on the mini.

A new project: an `instances/<name>.env` with the next two free ports, step 1 for its key, and a Caddy site as for
the others.

**The mini's install** (until 2026-12-23): the launch daemon `com.homelab.evh-serve.plist` ran `update.sh` there,
and Caddy joined each `<name>_internal` network. It is disabled (`sudo launchctl disable
system/com.homelab.evh-serve`), and its moved containers are stopped with their volumes, the rollback until
2026-12-30: `launchctl enable` and `bootstrap` it again, `docker start` the containers, and point the Caddyfile back
at `<name>-catalog:8080` and `<name>-mcp:8081`.

## Operate

- By hand, any time: `sudo systemctl start evh-serve.service` on `svc-1` (all instances). One instance, or
  `--force` to rebuild the catalog at the same commit:
  `EVH_EXTRA_COMPOSE=docker-compose.front.yml FRONT_BIND=100.108.94.75 update.sh <instance> [--force]`. Without the
  two variables the front is left as it is.
- A harness upgrade is the project's own pin change; the next run builds the image for it. The pin may be a commit or a
  tag (`@v0.9.0`, how the eval-data repos pin since 2027-01-01): sync.sh resolves a tag to its commit with `git ls-remote`,
  so the image is still `local/evh-serve:<commit>`, and a tag that does not exist fails the sync with its name.
  `./test_sync_pin.sh` checks the three shapes (commit, tag, none).
- Check: `journalctl -u evh-serve -n 10` on `svc-1`, or from the mini
  `docker exec caddy wget -qO- --header "Host: fleet-evals.tail6d0ed4.ts.net" http://100.108.94.75:18012/ | head -1`.

## Not covered

- The alert `evh-serve-stale` (since 2026-12-23) fires per catalog when it has not updated for 30 minutes:
  `update.sh` pushes `evh_serve_last_attempt_timestamp` and `evh_serve_last_success_timestamp{catalog}` when
  `EVH_VM_URL` is set (`evh-serve.service`). The mini's runs never pushed, so its catalog's failure went unseen for
  two days (2026-12-21 to 12-23).
- The image holds only the harness. A project whose catalog adapter imports more needs a Dockerfile change.
- A `reset --hard` while a page is read can show that page half old, half new, for one request.
- Old images (`local/evh-serve:<old ref>`) are not removed after an upgrade.
