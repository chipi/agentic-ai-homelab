# The documentation standard

The rules the writer follows and the reviewer cites. Each has an id; a review finding names it.

Sources: Diátaxis (diataxis.fr) for what a page is; the Google developer documentation style guide
(developers.google.com/style) and the Microsoft Writing Style Guide for how it reads; Write the Docs for
docs-as-code practice. Where they differ, this file decides.

## T: structure (Diátaxis)

| Id | Rule |
| --- | --- |
| T1 | One page, one type: tutorial, how-to, reference or explanation. A page that mixes them is split and the parts link to each other. |
| T2 | The title says what the reader gets. How-to: a task ("Restore a backup"). Reference: the thing ("Environment variables"). Explanation: the subject ("How the identity build works"). Tutorial: the outcome ("Run your first ingest"). |
| T3 | The first paragraph says what the page covers, who it is for, and what they have at the end. |
| T4 | Prerequisites come before the first step, as a list. |
| T5 | Steps are numbered, one action each, imperative, each with its expected result or success line. |
| T6 | Reference is complete and ordered like the thing it describes (flags in the CLI's order, fields in the schema's). It states defaults, types, limits and where each comes from. |
| T7 | Explanation gives context, the design, the trade-offs and the alternatives rejected. It has no steps and no flag tables. |
| T8 | Link, don't repeat. One canonical page per fact; other pages link to it. |
| T9 | One H1; headings never skip a level; every section is reachable from the nav or a parent page. |
| T10 | The README is the map: what this is, who it is for, the fastest path to a first result, then links to tutorials, how-tos, reference and explanation. The first runnable command sits in the first screen; the whole README stays short enough to read in a few minutes (about 150 lines). Install variants, feature lists and troubleshooting live in guides. |
| T11 | Tutorials follow one guaranteed path. No options, no "alternatively", no theory beyond one sentence. |

## L: language (Google / Microsoft style)

| Id | Rule |
| --- | --- |
| L1 | Lead with the answer. A section's first sentence is its point. |
| L2 | Second person, present tense, active voice: "The api writes a row", "Run `make docs`". |
| L3 | Short sentences, one idea each; split anything past about 25 words. Short paragraphs. A table cell past about 60 words becomes a list or its own section. |
| L4 | Plain words: use, not utilise; start, not initiate; because, not due to the fact that. |
| L5 | Define every term, acronym and code name where it first appears, or link to the glossary. |
| L6 | One name per thing, used every time. No synonyms for variety. |
| L7 | No filler or hedges: simply, just, easy, obviously, please note, it should be noted, basically. |
| L8 | Link text says where it goes ("the backup runbook"), never "here" or a bare URL in prose. |
| L9 | Sentence-case headings, no trailing punctuation. |
| L10 | List items are parallel: all fragments or all sentences, same grammatical shape. |
| L11 | Code, commands, paths, settings, field names and values in code formatting. |
| L12 | Numbers carry units and their source (the file, setting or measurement). Measured figures carry the date measured. |
| L13 | Global English: no idioms, metaphors or cultural references; spell out the first use of a number's unit. |
| L14 | Examples are real, copy-pasteable and show the output. Show the example before explaining it. |
| L15 | Say what is not supported or not covered, plainly, on the page the reader is on. |
| L16 | Comparisons and conditions first: "If the build fails, run …", not "Run … if the build fails". |

## R: the outside-reader bar (public repos)

Applies to every page an outsider can reach from the README. Private repos apply R3 and R5 only.

| Id | Rule |
| --- | --- |
| R1 | No provenance: sessions, chats, run sheets, rehearsals, who decided what and when, batch, item or issue numbers standing in for an explanation, the people, agents or models that wrote or reviewed the page. History goes in a changelog or an ADR's context, written for a reader. |
| R2 | No work in progress: no links into `docs/wip/`, no TODO, TBD or FIXME, no "draft" or "to build" labels, no half-written sections. |
| R3 | No private material: names the repo's rules forbid (its AGENTS.md or naming ADR lists them), internal hosts and addresses, real customer or publisher data, real people or shows named in accuracy or error verdicts, production transcript text, secrets. Use neutral examples ("voice A named as B"). |
| R4 | No internal state: what a branch holds today, which box runs what, "until the next batch". |
| R5 | Date only what decays (a measured figure, a known issue), never the page. |

## Severity, for the reviewer

- **Blocker:** wrong for the reader (a step that fails, an R2 or R3 leak in a public page, a broken nav path).
- **Major:** the reader is slowed or misled (T1 mixed type, T3 missing purpose, L5 undefined term on a
  first-tier page, R1 provenance, R4 internal state).
- **Minor:** polish (L7 filler, L9 heading case, L10 parallelism).
