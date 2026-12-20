---
name: docs-audit
description: Check documentation facts against the code at a given head and produce an inventory of every living doc marked current, stale or wrong, each verdict with the code line or commit that proves it. Content, not language. Use when asked whether docs are up to date, before a release or deploy, after a large merge, or as the first step of a docs alignment pass; docs-write fixes what it finds and docs-review judges the writing.
---

# docs-audit

Docs rot when code moves. This finds where, with evidence, before anyone rewrites.

## Steps

1. **Fix the head.** Name the commit you audit against (a release tag, a lock sha). Read code there,
   not on whatever branch is checked out.
2. **List the change surface:** `git log --oneline <last-release>..<head>` and `git diff --stat` for the
   same range. These are the areas most likely to have stale docs.
3. **Inventory the living docs** in scope: README, guides, architecture, API, runbooks, ADR/RFC indexes.
   Skip `docs/wip/` and change records unless asked.
4. **For each doc, check every checkable claim:** commands and flags (does the CLI accept them?), paths
   (do they exist?), defaults and limits (what does the code set?), counts ("six enrichers": count the
   registry), behaviour (read the function). Verdict:
   - **current:** every checked claim holds;
   - **stale:** describes an older truth (renamed, moved, superseded);
   - **wrong:** says something the code never did, or contradicts it.
5. **Each verdict carries evidence:** `path:line` in the code, or the commit that changed it.
6. **Doc and code disagree and the code looks wrong:** that is a code finding for the code's owner,
   not a doc fix. List it separately.

## Output

A table in the scratchpad (not the repo): doc path, type, verdict, the claims checked, the evidence, the
fix needed. Then counts per verdict, the code findings, and a not-covered list (claims you could not check
and why).

## Not covered

- Language and structure: `docs-review`.
- Claims that need a live system (prod config, a running service): name them as unverified.
