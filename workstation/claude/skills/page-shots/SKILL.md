---
name: page-shots
description: Take pictures of a running web app's pages on its real data with the project's own shots command, at phone and desktop widths in light and dark, and read them before reporting — sideways overflow, cut or clamped text, overlapping columns, empty states that should hold data, banned words. Use when asked to "show me how it looks", "take screenshots", "send pictures of the screens", "check it on real data", after any change a reader can see and before telling the operator it is done, or when a browser test passes and the page still needs a human look.
---

# page-shots

A passing test says the page did not break a rule someone wrote down. A picture says what the
reader gets. Two failures this prevents: reporting a visible change as done without having looked
at it, and writing a new throwaway browser script for every look.

## The project's command

The pictures come from the project, not from this skill, so they use its sign-in, its data and its
routes. Find it in this order:

1. the repo's `AGENTS.md` (a "pictures" or "saved tooling" entry);
2. a `shots` target: `grep -n '^shots:' Makefile`;
3. a script: `ls web/scripts/shots.* scripts/shots.* 2>/dev/null`.

A project with none has no saved way yet. Then write one in the project (not here) on the browser
driver it already has, with these properties, and add it to the project's `AGENTS.md`:

- it signs in the way the project's dev app does;
- it aborts every request that is not a read, so a look can never write;
- it takes pages, a width and a colour scheme, and a named set of the pages a review looks at;
- it exits non-zero, naming the page, when the page scrolls sideways or throws an error;
- it prints one line per page with the picture's absolute path, under a git-ignored folder in the
  repo or the session scratchpad, never `/tmp`.

## Steps

1. **The app runs on the code you changed.** A server that does not reload must be restarted
   first; a dev server can serve a stale module right after a file is rewritten, so take the
   picture again if it shows the old page.
2. **Take the set.** The named review set at phone width in light; the pages you changed also in
   dark and at the narrowest phone width; anything with columns also at desktop width.
3. **Read the command's lines.** A sideways overflow or a page error is a fault to fix, not a
   note for the report.
4. **Open the pictures and look.** For each page you changed, and two you did not:
   - text cut mid-word, clamped, or running under another element;
   - columns that collide at the narrow width; a row whose parts wrap badly;
   - numbers in a different face or size from their neighbours;
   - an empty block where the data exists (read the route's answer before calling it empty);
   - words the project bans in reader-facing text, and anything its design rules forbid
     (read the project's design file for the page's section);
   - light and dark both: a mark that vanishes on one ground.
5. **Fix, then take the changed pages again.** Report from the last pictures, not from the first.
6. **Send the operator the pictures that answer the ask,** with one line saying what each shows.

## Judging what you see

The command's exit is evidence about overflow and errors only. Whether the page is right is your
reading of the picture against the ask and the project's design rules. Say which pictures you
opened and which you did not: "taken" is not "looked at".

## Not covered

- Native shells (an iOS or Android build): they have their own tours.
- Motion, gestures and sound.
- Anything behind a real sign-in the dev app does not offer.
