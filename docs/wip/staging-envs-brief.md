# Staging on svc-1: a brief for infra

**Date:** 2026-12-25. **For:** infra, to assess and plan. **Status:** an idea; nothing built.

## The ask

The operator wants staging environments on `svc-1`: one for Close Listening, and some for other projects built on the
same foundation. Each one gets its own Docker engine. Development stays on the X3.

## What svc-1 has

All figures were read on 2026-12-25 from VictoriaMetrics and the box itself.

| | Figure |
|---|---|
| CPU | i5-13500T, 20 threads; load about 2.8 |
| Memory | 61 GiB, no swap in use |
| Memory peak of the homelab services | 16.1 GiB over the last day |
| Disk | 468 GB NVMe, 320 GB free |
| GPU | none; model calls go through LiteLLM to the DGX |
| Already there | user `rehearsal`'s rootless engine for the load gate, in a slice capped at MemoryHigh 21 GiB, MemoryMax 24 GiB, 12 CPUs |

Prod (`prod-podcast`) for comparison: 15.2 GiB of RAM with a 7-day peak of 14.7 GiB, and 114 GiB of disk in use.

## What fits

After the homelab services' peak (16 GiB) and about 8 GiB of headroom, **about 37 GiB is left** for rehearsal and the
staging environments together.

- **Rehearsal at its full cap (24 GiB)** leaves about 13 GiB: one prod-sized stage at most, and a tight one.
- **Several stages** fit only if each is smaller than prod. For example, about 6 GiB each without the full nightly
  pipeline, on a corpus subset. Or rehearsal runs only on demand, with its cap given back between runs.
- **Disk** holds two full prod-sized copies (114 GiB each) at most. More than that needs corpus subsets.
- If that is not enough, the other candidate is **ci-1**: 30 GB of RAM, about 26 GB free outside CI peaks, and
  178 GB of disk free. But it is the CI box, so a stage would compete with CI jobs.

## The proposed pattern: one per environment

The same pattern as `rehearsal`:

1. **Its own user** (`stage-closelistening`, `stage-<project>`) with **its own rootless Docker engine**. It cannot
   see or touch the homelab services' containers, and a stage mistake cannot break them.
2. **Its own capped share of the box:** MemoryHigh and MemoryMax, a CPU quota, and a lower IO weight than the
   services. A runaway stage then fails as its own OOM, not the box's.
3. **Its own ports and names:** a port range per environment (not 18000-18099, which the homelab uses) and Caddy
   names such as `stage-cl.tail6d0ed4.ts.net`, served by svc-1's Caddy.
4. **Its own data and secrets:** its own database copy and its own keys: a LiteLLM key with a budget, a Langfuse
   project and a GlitchTip project. Never prod's, and never the load gate's (`rhx_*`, `/srv/rehearsal`).
5. **Deployed from the same compose and pipeline as prod,** with a stage overlay, so a stage proves the real deploy.

## For infra to decide

- **Which projects:** the list, and which ones share Close Listening's foundation closely enough to share one
  pattern or one overlay.
- **Sizing:** per environment, a full prod copy or a trimmed one, and what trimmed means (corpus subset, no nightly,
  smaller models).
- **Rehearsal's cap:** whether it stays permanent at 24 GiB, or is given back between gate runs.
- **Who deploys:** a GitHub Actions runner on svc-1 (one exists) or the operator's pipeline from the X3. This needs a
  tailnet grant for whatever pushes the deploy.
- **Lifetime:** always on, or started for a release and stopped after it.

## What homelab does once infra decides

- **The users, the slices and the engines:** setting them up on `svc-1`, in the same pattern as `rehearsal`.
- **Routing:** the Caddy names, and svc-1's Alloy scraping each stage, labelled by environment.
- **Visibility:** a capped share of the box for each environment on the hub's `svc-1` card.
- **Budgets:** LiteLLM keys with budgets, through mint-credential.

## Not covered

- I have not measured Close Listening's footprint on a trimmed corpus.
- I have not checked what the other projects need.
- I have not checked rehearsal's real peak; its slice was not found by name today.
