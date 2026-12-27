---
name: decision-register
description: Turn the operator's recorded words into rows of a project's decision register, without inventing or tidying a quote — read the record from the last registered entry, write one row and one block per decision in the register's own form, mark what was the build's choice and not the operator's, amend settled rows with a dated note, close the open questions the answers settle, and check every quotation against the record with a script. Use when asked to "update the register", "record today's decisions", "bring the register up to date", after a survey of open questions is answered, or before a hand-over when decisions were made since the register's last row.
---

# decision-register

A decision is the operator's words, dated. The register row quotes them; it never paraphrases them
into something firmer. Two failures this prevents: a row that records the build's choice as the
operator's, and a quotation that is not in the record.

## What the project must have

| Thing | Example | Ask if missing |
| --- | --- | --- |
| The record of the operator's words, appended as they arrive | `docs/wip/operator-said.md` | where his words are kept |
| The register: numbered rows, each with a block of why and state | a "decisions" section of the architecture doc | which file, which numbering |
| The lists that track open questions | `OPEN-DECISIONS.md`, a waiting-on-operator list | whether any exist |
| The project's own doc checks | `scripts/doc_check.py`, a link check, a strict docs build | none: then say so in the report |

Read the project's `AGENTS.md` section on decisions first; its rules win over this skill.

## Steps

1. **Find where the register stops.** The last row's number and date, and the first entry of the
   record that no row covers. Read the record from there to its end, all of it.
2. **Read the last five rows and their blocks** as the model for length, voice and structure.
3. **Sort each entry:** a decision (his words settle something), an answer to a question (quote the
   question and the option he picked), a question or a remark (not a decision: leave it out, or
   put it in the open list), a go for one action (record the action and that it was for that
   instance only).
4. **Write the rows.** One per decision or tight group. In each:
   - his words, exactly as recorded; words typed with errors are followed by the recorded reading,
     "(read as: …)"; where the record says a reading is the session's or that a part was unreadable,
     the row says so;
   - what the build chose that he did not say, named as "the build's choice, not the operator's";
   - facts of what was built or measured only from commit messages, job logs and the record; a
     number found in none of them is left out or its source is named.
5. **Amend, don't rewrite.** A row an answer settles or changes gets a dated note in its row and
   its block; the original text stays.
6. **The open lists.** Mark what the answers settle as answered, in each list's own manner; add
   what became open; keep the rest with what is still awaited.
7. **Versions and ranges.** Bump the register's version and every place that states its range
   (`grep` the old last row's id across the repo).
8. **Check the quotations:**

   ```bash
   python3 ~/.claude/skills/decision-register/scripts/check_quotes.py \
     --register <register file> --record <record file> --from <first new row id, e.g. L128>
   ```

   Each line it prints is a quotation in the new rows and blocks that is not in the record. Read
   every one: a UI label or a log line quoted from elsewhere is fine and is named as such in the
   report; a quotation of the operator that is not in the record is removed or corrected.
9. **Run the project's doc checks** and keep them green.

## Report

Rows added and amended (ids and titles); open items closed and added; what was not recorded and
why; where his words did not support what was asked for; the script's output and the checks' last
lines. The session that asked commits; this skill does not.

## Not covered

- It cannot tell whether a reading of a mistyped message is right: that was settled when the
  message was recorded, by stating the reading back to the operator.
- A dated note added to an earlier row (step 5) is outside the script's range: read its quotation
  against the record by eye.
- The script checks straight-quoted strings of twelve characters or more. A quotation in other
  marks, or a short one, is read by eye.
