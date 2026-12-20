---
name: docs-review
description: Review documentation pages for structure and language, not facts, against a world-class standard (Diátaxis page types, Google and Microsoft developer style, the outside-reader bar for public repos), and return an ordered list of findings with rule ids, file:line, and a suggested rewrite. Read-only. Use when asked to review, critique or grade docs, before merging a docs change, or as the reviewer step after docs-write. Loaded by the docs-reviewer agent.
---

# docs-review

Fresh eyes on finished pages. You edit nothing; the writer applies your findings. The standard you judge
against is `~/.claude/skills/docs-write/reference/standard.md`; read it first and cite its ids.

## Scope

Structure and language only: what each page is, how it is organised, how it reads, what leaks into it.
Whether a fact matches the code is `docs-audit`'s job; if a fact looks wrong, note it in one line under
"Outside scope" and move on.

## Order of work

1. **Scan:** `python3 ~/.claude/skills/docs-review/scripts/reader_scan.py <pages> [--public]
   [--deny NAME …]`. Its output is a net, not a verdict: confirm each hit in context.
2. **Map:** for each page, name its Diátaxis type as written (or "mixed: <types>"), and the type it should
   be, with the split plan when it is mixed. A mismatch (T1) is the first finding for that page.
3. **Read each page in full, as a stranger.** First-tier pages (the README and what it links) first. Read
   long pages with the Read tool in chunks (`offset`/`limit`); Bash truncates large output. Note where you
   stopped understanding and why: that is usually T3, L5 or T8.
4. **Check the R rules** on every public page an outsider can reach. R3 needs reading: the scanner's
   `--deny` only finds names the caller passed. Get the forbidden-name list from the brief or the repo's
   AGENTS.md / naming ADR; real people and shows in error verdicts count even if no list names them.
5. **Write the findings.** Merge repeats of one rule on one page into a single finding with line ranges.

## Output contract

First line: `verdict: ready | ready-with-fixes | not-ready`, then:

- **Findings**, most severe first. Each: `severity | rule id | path:line | what is wrong | suggested
  rewrite` (the rewrite is a concrete sentence or structure, not advice).
- **Page map:** path, type as written, type it should be, one-line verdict.
- **Outside scope:** facts that look wrong, for `docs-audit`.
- **Not reviewed:** pages or sections you did not read, and why.

Blockers and majors decide the verdict: any blocker is `not-ready`; majors only is `ready-with-fixes`.

## Judging the scanner's kinds

- `wip-link`, `placeholder`, `deny` on a public page: blocker.
- `provenance`: major on a reader-facing page; acceptable inside an ADR's context or a changelog when
  written for a reader, not as session history.
- `dead-link`: blocker for relative targets; the docs build is the authority on nav-wired sites.
- `no-h1`, `heading-jump`: major (T9).
- No findings is not quality. The scanner sees patterns; T1, T3, L1 and L5 need reading.

## Not covered

- Spelling and grammar beyond markdownlint; no prose linter (Vale) is installed, and adding one is a
  dependency decision.
- Rendered output and diagrams: look at the built site.
