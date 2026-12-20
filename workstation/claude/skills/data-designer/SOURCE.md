# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/data-designer` at commit
`9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go). Licence: Apache-2.0 (NVIDIA; see
`skill-card.md`). Not installed with NVIDIA's `npx skills add`.

**Left out:** `evals/config.yml` (NVIDIA's evaluation config, not used when the skill runs). One line in it,
`api_key="unused-for-script-only"`, is a placeholder that this repo's secrets-guard hook treats as a secret
assignment; the operator chose to drop the file rather than loosen the hook (2026-12-20). `evals/evals.json`
is kept.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Reviewed before copying

- `scripts/get_person_object_schema.py`: reads a locale's persona Parquet schema from the installed
  `data-designer` package and prints it. No writes, no network.

## Before using it here

- The `data-designer` library is not installed; installing it is a new dependency: ask first.
- It writes a Python generator script into the current directory and calls an LLM for each generated column:
  point it at the LiteLLM gateway, and count the calls before a full run.
- Its SKILL.md says "do not explore the workspace first". Our rules still apply (investigate before asking,
  temp files under the scratchpad).
