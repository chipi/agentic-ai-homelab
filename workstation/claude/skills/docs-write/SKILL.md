---
name: docs-write
description: Write or rewrite documentation to a world-class standard. Diátaxis decides what each page is (tutorial, how-to, reference, explanation), the Google and Microsoft developer style guides decide how it reads, and a public repo adds an outside-reader bar (no provenance, WIP, private names or internal state). Ships the standard with rule ids, page skeletons, and a self-check before review. Use when writing a new doc, rewriting or aligning existing docs (README, guides, architecture, runbooks, API pages, ADR/RFC indexes), or making docs fit to publish. docs-audit checks facts against code, docs-review judges the writing, docs-preflight checks the build.
---

# docs-write

You write pages a stranger can use. The standard is in `reference/standard.md` (rules T, L and R with ids);
the skeletons are in `reference/templates.md`. Read the standard once per session before writing.

## The loop

1. **Know what is true.** Write from the code at the head you document, not from older docs or memory.
   If an audit exists (`docs-audit`), start from its stale and wrong list. A fact you cannot confirm in
   code or a measured output is left out or marked as unverified, never guessed.
2. **Decide the page's type (T1)** before writing a word. If an existing page mixes types, split it and
   link the parts.
3. **Start from the skeleton** for that type. Title (T2), purpose paragraph (T3), then the body.
4. **Write to the L rules.** Lead with the answer, second person, active voice, short sentences, one name
   per thing, examples before explanation, every number with its source.
5. **Public repo: apply the R rules** to every page reachable from the README.
6. **Self-check before handing over:**
   - `python3 ~/.claude/skills/docs-review/scripts/reader_scan.py <changed files> [--public] [--deny NAME]`;
     resolve every finding or say why it stands.
   - Read the page top to bottom as someone who has never seen the project. Can they act on it?
   - `docs-preflight`: the strict build and markdownlint pass.
7. **Hand to review.** A fresh reviewer with `docs-review` (the `docs-reviewer` agent) reads the changed
   pages. Apply its blockers and majors; minors at your judgement.

## Rewriting someone else's page

- Keep every fact that is still true; move, don't delete, content that belongs on another page (T8).
- A rename or move: grep the repo for the old path and title, and fix every link.
- Never paper over a doc-code disagreement. Find which is wrong; a code bug goes to the code's owner.

## Not covered

- Whether the facts are current: that is `docs-audit`.
- Visual design of the docs site (theme, navigation chrome).
- Translation and localisation.
