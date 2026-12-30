# ADR-0017 — Three environments: prod, stage and dev

**Status:** Accepted (2026-12-25, operator: "make sure we have separation prod/stage/dev and introduce stage here").
**Date:** 2026-12-25

## Context

Close Listening ran in two places: prod on the VPS (`prod-podcast`) and dev on the X3, plus the load gate's
rehearsal copy on `svc-1`. Two more projects (fintel and bathys) are being built on the same foundation. On
2026-12-25 the operator decided in infra's chat:

- Close Listening gets a stage on `svc-1`, trimmed and always on, merged with rehearsal;
- fintel and bathys get the same pattern once they have a deployable stack.

Some separation is already in place: the `environment` label carries `prod`, `dev` and `operations`, and LiteLLM
keys are per caller. But nothing yet says what each environment may touch, so "stage" could easily borrow prod's
keys, data or alert routes.

## Decision

Every app runs in at most three environments, plus the homelab's own services:

| | prod | stage | dev | operations |
|---|---|---|---|---|
| **What** | serves users | the release candidate, deployed the way prod is | a developer's or agent's working copy | the homelab services (Grafana, LiteLLM, GlitchTip, Langfuse, the hub...) |
| **Where** | the VPS (`prod-podcast`) | `svc-1`, one Linux user per app (Close Listening: `rehearsal`; later `stage-fintel`, `stage-bathys`), each with its own rootless Docker engine and capped slice | the X3 (dev engine, worktrees) | `svc-1` (and what stays on the mini) |
| **Data** | prod's | a copy, never prod's live stores (Close Listening: `stage_cl`, from rhx_clone_rebuild4) | fixtures and copies | its own |
| **Deploy** | `deploy-prod.yml` | its own `deploy-stage` workflow on the stage user's runner, from prod's compose plus a stage overlay | by hand | from this repo, in place |
| **Label** | `environment="prod"` | `environment="stage"` | `environment="dev"` | `environment="operations"` |

**The rules that keep them apart:**

1. **Credentials are per environment and never shared.** Stage gets its own:
   - LiteLLM key, with a budget, through mint-credential;
   - Langfuse project;
   - GlitchTip project, named `<app>-stage`.

   A prod key or DSN in a stage or dev env file is a defect. Dev keys stay on the free DGX models (mint-credential).
2. **Data flows only downwards.** Prod's data may be copied into stage or dev; nothing in stage or dev writes to
   prod's stores, buckets or queues. The load gate's rhx_clone_rebuild4 stays frozen and read-only, so its timings
   compare release to release.
3. **Each signal names its environment.** Every metric, log and trace an app sends carries `environment`. svc-1's
   Alloy sets `environment="stage"` on what it scrapes from a stage.
4. **Alerts stay in their lane.** Prod's alert rules select prod (`environment="prod"` or prod's instance), so a
   stage failure never fires a prod alert. Stage alerts, where wanted, go to a route that does not page.
5. **The boxes protect each other.** On `svc-1`, `system.slice` (the homelab services' containers) has
   `MemoryLow=16G`. Each stage user's slice has a `MemoryMax`, and its containers set `oom_score_adj: 500`. Under
   pressure the kernel reclaims and kills a stage before a service.
6. **Each environment has its own addresses.**
   - Stage ports are `28300-28399` on svc-1 for Close Listening, with a block per later app. They never use
     `18000-18099`, the homelab's. fintel's block is `28400-28499` (2026-12-29) and Bathys's `28500-28599` (2026-12-30), bound to svc-1's tailnet address.
   - Stage Caddy names are `stage-<app>.tail6d0ed4.ts.net`.
   - Dev gets no tailnet names.
7. **Promotion runs dev, then stage, then prod (a target, not yet enforced).** A change should reach prod only
   through the same compose that stage ran. Nothing enforces it yet: `deploy-prod.yml` doesn't require a stage run,
   and making it do so is a gate change for the operator's go.

**Who does what:**

- **infra** owns each app's stack: the compose, the stage overlay, the deploy workflows and the data copies.
- **homelab** owns the boxes, the slices, the routing, the observability and the credentials.

## Consequences

- **Positive:**
  - a release is proven on the real compose before prod;
  - a stage failure can't page as prod, or spend prod's budget;
  - fintel and bathys get the same pattern for nothing.
- **Negative:**
  - there's one more set of credentials, projects and alert routes to keep per app;
  - `svc-1` now carries stage load beside the services, which `MemoryLow` and the OOM scores guard, but which still
    shares CPU and disk.
- **Neutral:** the X3 stays dev, and rehearsal's load gate keeps its own frozen copy beside the stage's.

## Before Close Listening's stage sends its first signal

- **Audit the prod alert rules:** every rule on an app's signals must select prod, so a `stage` series can't match
  it. **Done 2026-12-25:** 15 of the 62 rules that read Close Listening's signals had no prod pin, 11 on delivery and
  the digests, 2 on backups and 2 on the player API. With the operator's go, each now excludes stage
  (`environment!="stage"` on metrics, `-environment:stage` on logs). Old and new queries returned identical results
  on that day's data.
- **Mint the stage's credentials,** and record each in `docs/recipes/agent-access.md`.

## Alternatives considered

- **Stage on the VPS beside prod.** It has no headroom: prod peaks at 14.7 of its 15.2 GiB.
- **Stage on the X3.** The X3 is shared with every worktree's runs, with load 8-13 and 31 GB of swap in use, so it
  can't measure anything prod-like.
- **One shared set of credentials, told apart by tags.** One leaked or misrouted key would reach prod, and budgets
  can't be separated.
