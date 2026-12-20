# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/skillevaluator` at commit
`9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go), skill version 1.0.1. Licence: Apache-2.0
(NVIDIA; see `skill-card.md`). Not installed with NVIDIA's `npx skills add`. No scripts.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## How this repo evaluates skills (decided 2026-12-20, homelab session, on the operator's go)

- **Installed on the X3:** `uv tool install --python 3.13 "skillevaluator[all]"` gave v1.5.0, the newest on PyPI
  (NVIDIA's `BENCHMARK.md` ran 1.6.10, which is not published). On the lean-ctx shell allowlist since 4c67492.
- **Used:** keyless Tier 1 only, $0, no Docker, no provider key in the environment:
  `skillevaluator validate workstation/claude/skills --profile default --tiers 1 -r json,markdown -o <scratchpad>/skilleval`.
- **Not used yet:** Tier 2 (embeddings) and Tier 3 (agents with and without the skill, judged by a model). Tier 3
  needs 3-5 real cases per skill written by the operator, Docker and model spend; take it up for one skill that
  matters, with a cost estimate first.
- **Not a CI gate:** the first run (2026-12-20) failed 35 of 42 skills, mostly on findings that are not defects:
  - untracked local `__pycache__` bytecode (gitignored, not in the repo);
  - "credential access" for skills whose job is to read a `.env`, such as `compose-check` and `secrets-scan`;
  - a "critical" tainted flow in `telemetry-probe` that passes the path as a quoted positional argument to
    `bash -c`, not into the script text;
  - SkillSpector stopped early on 33 skills ("could not resolve a command").

  It found four real defects, fixed the same day: `triage-fleet-review`'s frontmatter was not valid YAML (an
  unquoted `: ` in the description), and `close-arc`, `gpu-mode` and `session-handoff-msg` had `<...>` placeholders
  in their descriptions, which the Agent Skills spec forbids.
- **Gate later:** only a check with no false positives on the current skills, for example frontmatter schema.
- Keyless commands (`quality-check`, `tier1 --no-llm`) need no model. `tier1 --no-llm` and `security-scan`
  download SkillSpector and Gitleaks when missing: that is an install too.
- LLM tiers can use the LiteLLM gateway (`SKILL_EVAL_LLM_PROVIDER=openai-compatible`, `SKILL_EVAL_LLM_BASE_URL`,
  `SKILL_EVAL_LLM_API_KEY`); a key comes from `mint-credential`, never from a file search.
- Tier 3 starts agents in Docker. On the Mac mini that means the dev engine only (`DOCKER_CONTEXT=dev`).
- Its quality score expects `## Prerequisites`, `## Limitations` and `## Troubleshooting`; our skills say
  `## Not covered`. Adjust with `--quality-config`, not by renaming our sections.
