# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/skillevaluator` at commit
`9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go), skill version 1.0.1. Licence: Apache-2.0
(NVIDIA; see `skill-card.md`). Not installed with NVIDIA's `npx skills add`. No scripts.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Before using it here

- The `skillevaluator` CLI is not installed (2026-12-20: `which skillevaluator` finds nothing). Installing it
  (`uv tool install --python 3.13 "skillevaluator[all]"`) is a new dependency: ask the operator first.
- Keyless commands (`quality-check`, `tier1 --no-llm`) need no model. `tier1 --no-llm` and `security-scan`
  download SkillSpector and Gitleaks when missing: that is an install too.
- LLM tiers can use the LiteLLM gateway (`SKILL_EVAL_LLM_PROVIDER=openai-compatible`, `SKILL_EVAL_LLM_BASE_URL`,
  `SKILL_EVAL_LLM_API_KEY`); a key comes from `mint-credential`, never from a file search.
- Tier 3 starts agents in Docker. On the Mac mini that means the dev engine only (`DOCKER_CONTEXT=dev`).
- Its quality score expects `## Prerequisites`, `## Limitations` and `## Troubleshooting`; our skills say
  `## Not covered`. Adjust with `--quality-config`, not by renaming our sections.
