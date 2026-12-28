---
name: ladder-run
description: Run a Recce test set through the ladder on the host of the Studio, server and render node with one command — check, project and import through the Studio, three full passes from scratch, the ruler and compare, the coach, a splat, and the panels and tables copied back. Also re-measures an existing project at a named commit after the ruler or the coach changes. Use when asked to "run the next set", "run hovo (or aukerman, courtyard, iuvanum) through the ladder", "do the three runs on this set", "measure it again with the new ruler", or "run the coach on the sets again".
---

# ladder-run

```bash
L=~/.claude/skills/ladder-run/scripts/ladder.py
python3 $L list
python3 $L run <set> --out <local dir> --dry-run                  # contacts nothing
python3 $L check <set> --out <local dir>                          # asks the host, changes nothing
python3 $L run <set> --out <local dir>                            # the whole ladder
python3 $L measure-only <set> --out <local dir> [--at <commit>]   # ruler, coach, fetch only
```

The ladder host comes from the environment or arguments, never from this skill:

| Variable | Argument | What |
|---|---|---|
| `LADDER_HOST` | `--host` | its ssh name |
| `LADDER_WORK` | `--work` | a folder there for jobs, state, worktrees and results; not under `/tmp` |
| `LADDER_RECCE_REPO` | `--recce-repo` | the Recce checkout there |
| `LADDER_DATA_DIR` | `--data-dir` | optional; default the host's `RECCE_DATA_DIR`, else `~/.cache/recce` |
| `LADDER_SETS_FILE` | | optional, on this machine: a person's own existing projects |

The Studio token is read on the host (`$RECCE_STUDIO_TOKEN` there, else the Studio home's `token`
file); it is never an argument. `run` creates projects and starts passes on the owner's Studio, and
switches its open catalog to "Test sets": say so before the first run of a session.

The catalog that was open before is opened again when the job ends, also when it fails. It is left as
it is, with a `WARNING` line, when anything is running by then; `status <set>` says which catalog is
open. A job that is killed outright (`KILL`, a reboot) switches nothing back until a later run.

The script goes to the host through `host-run` when it knows the host's name, else over plain `ssh`;
the `transport:` line says which.

## Own projects

Existing projects are not listed in this skill (its repository is public). Keep them in a file of
your own, outside any repository, and name it in `LADDER_SETS_FILE`. They work with `measure-only`,
`check`, `status`, `watch` and `fetch`:

```json
{"sets": [
  {"name": "porch", "existing": {"catalog": "Default", "project": "Front-porch"}},
  {"name": "attic-shelf", "existing": {"catalog": "Default", "project": "Attic-shelf"},
   "not_checked": ["photograph count"]}
]}
```

`name` is what you type (`[A-Za-z0-9._-]`), `project` the project's name in the Studio, `catalog`
its catalog (default "Test sets").

## Running it

- Each pass is measured on its own as soon as it ends, while the next one runs (`single/<rec>/`), so
  there is something to look at after the first. The runs are compared after the last one. `fetch` at
  any time copies back what exists so far. The ruler shares the host with the running pass, so read
  the passes' timings with that in mind.
- The passes take hours. Start `run` with the `long-job` skill on this machine and arm its Monitor.
  The job on the host is detached by `long-job` as well, so it survives this command dying: the same
  `run` command, `watch <set>` or `status <set>` picks it up. A driver once died with its ssh session.
- Watch the output as it is. Do not pipe a watched log through `cut` or anything else that buffers: a
  watch stayed silent for an hour that way.
- Lines from the host start with `host|`. The command ends with `EXIT=`: 0 clean, 1 finished with
  problems, 2 refused or stopped, 3 the host stopped answering (the job may still run).
- Run again to resume: finished passes, scorecards and the splat are not repeated. `--fresh` runs new
  passes (use it after a change to reconstruction). `--skip STEP` and `--only STEP` take `check`,
  `project`, `passes`, `measure`, `coach`, `splat`, `fetch`.
- A second ladder run, or any pass, capture or import already running, makes `check` refuse.
  `--beside` overrides; ask first, because timings and memory are then shared.
- A splat is added to a finished pass (`add: ["splat"]`); it cannot be combined with from-scratch.
- The node that trains splats must be awake; if only a laptop can, keep it awake for the splat step.
  `check` prints which node can make what.

## Judging the output

The output is evidence, not a verdict.

- A difference between two groups counts only by the ruler's own rule (Recce's
  `docs/reference/ruler.md`): three runs against three, ranges that do not overlap; about one figure
  in ten separates by chance.
- Identical runs (a pass at a phone's poses) are one sample, not three.
- A set with a reference is judged by the reference figures first; completeness and surface agreement
  have ranked best a run whose cameras were in doubt.
- Look at the panels (`panel*.png`), and have the person look at them.
- At a set's first outcome, ask for an independent advisor review before calling conclusions settled.
- A `WARNING` or `PROBLEM` line is part of the result; report it with the figures.

## Adding a set

Before it goes into `sets.json`: check the licence on the source's page, the size against the host's
free disk, and that the download works. Then add `name`, `title` (the project's name), `camera`,
`workflow` (`camera`, `drone`, `uw-action`), `url`, `licence`, `source` (`dir`, `zip`, or anything
`bsdtar` reads), `photos` globs, `leave_out` (preview pictures and the like), `expected_photos`,
`reference` if there is one, `fetch` commands, `notes`, and `not_checked` for whatever was not
established. No dataset is ever committed. Check it with `check`, and run
`python3 ~/.claude/skills/ladder-run/scripts/test_ladder.py`.

## Limits

- A project whose results were moved to another disk is not found by folder: `--project-dir`.
- `measure-only` takes the passes this skill recorded, else the last from-scratch full passes of the
  project; `--recs` names them.
