# ali-tryout — the Alibaba token plan's models in coding harnesses

The operator's Alibaba token plan (a subscription, `DASHSCOPE_API_KEY_BAKEOFF` on the mini) serves 15 chat models
and an `auto` router. This folder makes all of them usable in seven coding harnesses, on the X3 and on a laptop,
for trying models out (operator 2026-12-04), with the operator's Claude Code subagent roles loaded into every
harness that has subagents:

| Harness | Run | Config written | Subagent roles |
|---|---|---|---|
| Claude Code (`claude-gw`) | `claude-gw [alias]` | `~/.config/ali-tryout/` (picker, tiers, session agents) | tiers plus the advisor as a session agent (see below) |
| opencode | `opencode`, provider "Alibaba token plan" | `~/.config/opencode/opencode.json`, `agents/ali-<role>.md` | yes, `ali-<role>` subagents |
| pi | `pi --model alibaba/ali-glm-53` | `~/.pi/agent/models.json`, `agents/ali-<role>.md`, `extensions/subagent/` | yes, the `subagent` tool with `ali-<role>` agents |
| DeepSeek Harness | `dsh-ali [profile]` | `~/.config/ali-tryout/dsh-alibaba.patch.yml` (an overlay only `dsh-ali` loads) | no: its subagent tool takes no named roles from config |
| Qwen Code | `qwen-ali` | `~/.qwen/settings.json` (`modelProviders`), `~/.qwen/agents/ali-<role>.md` | yes, `ali-<role>` subagents |
| Crush | `crush` | marked block in `~/.config/crush/crushrc` | no: no user-defined subagents in its docs |
| goose | `goose-ali` | `~/.config/goose/custom_providers/alibaba_plan.json`, recipes in `~/.config/ali-tryout/goose-recipes/` | yes, as recipes for its `delegate` tool |

Plain `claude`, `dsh`, `qwen` and `goose` stay on their own accounts and providers; `claude-gw`, `dsh-ali`,
`qwen-ali` and `goose-ali` are the plan's launchers. Crush has no such split: its providers are global, so `crush`
itself starts on the plan (`alibaba-plan/ali-qwen37-plus`, large and small), and the other providers stay selectable.
The previous `claude-gw` (the coding bake-off's 13 models, several on pay-per-token APIs) is kept as `claude-gw-bakeoff`.

| File | What |
|---|---|
| `models.json` | the one table: LiteLLM alias, the plan's model name, label; the default; the subagent roles (model, tools, description, claude-gw tier) |
| `agents/<role>.md` | the role prompts, copied from the operator's `~/.claude/agents` and adapted only where Claude-specific; `{{advisor}}` becomes the advisor's agent name in each harness |
| `install.sh` | per machine: fetch the key from the mini, write every installed harness's config, install the launchers; it installs no tool |
| `configure.py` | the config writer `install.sh` runs; a harness that is not installed is skipped with a message (backs each file you may edit up as `*.bak-ali-tryout` first) |
| `claude-gw`, `dsh-ali`, `qwen-ali`, `goose-ali`, `restore_model.py` | the launchers (each reads the key file when it starts) and `claude-gw`'s guard for plain `claude`'s default model, symlinked into `~/.local/bin` and `~/.config/ali-tryout` (a `git pull` updates them; a `models.json` or prompt change needs `install.sh` again) |

## Subagent roles

One table, in `models.json`, mirroring the Claude Code agents in `~/.claude/agents` (their bodies are the prompts in
`agents/`). The reviewer is on a different model family from the implementer on purpose.

| Role | Model | Tools | claude-gw tier |
|---|---|---|---|
| `advisor` | `ali-glm-54` | read, grep, bash | fable |
| `planner` | `ali-glm-54` | read, grep, glob; may call the advisor | sonnet |
| `implementer` | `ali-qwen37-plus` | all; may call the advisor | sonnet |
| `reviewer` | `ali-deepseek-v4-pro` | read, grep, glob, bash; may call the advisor | sonnet |
| `explore` (Claude's `Explore`) | `ali-deepseek-v41-flash` | read, grep, glob, bash | sonnet |
| `tester` | `ali-qwen38-flash` | all but the advisor | haiku |
| `docs-writer` | `ali-qwen38-flash` | all but the advisor | haiku |

The ladder (operator, 2026-12-10): the advisor at the top on `ali-glm-54` (`claude-gw`'s fable tier), opus a step below on
`ali-qwen4-max` (`models.json` `claude_tiers`, since no role names it).

opencode, pi, Qwen Code and goose name them `ali-<role>` (so they never collide with the operator's own agents) and
run each on the model above. The read-only roles get edit and write denied (opencode permissions) or left out of the
tool list (pi, Qwen Code); goose recipes carry the "read-only" rule in the prompt only, since a recipe's
`developer` extension has no per-recipe tool filter. "May call the advisor" is a permission in opencode (a `subagent`
rule for `ali-advisor`) and the `agent` tool in Qwen Code; pi's and goose's subagents cannot launch another subagent,
so the prompt tells them to name the fork in their return instead.

`claude-gw` has three model slots, not seven. Claude Code's tiers map as `opus` = the advisor's model,
`haiku` = the tester's and docs-writer's model (they must agree; `configure.py` checks), `sonnet` = the model you start
`claude-gw` on, so the planner, implementer, reviewer and Explore run on the start model, not on their table model.
`CLAUDE_CODE_SUBAGENT_MODEL` (one model for every subagent) is unset. The operator's `advisor` agent says
`model: fable`. `claude-gw` maps the fable tier (`ANTHROPIC_DEFAULT_FABLE_MODEL`, set in `claude-gw-settings.json` since 2026-12-19, because `~/.claude/settings.json` pins fable to Anthropic for plain `claude` after the gateway value leaked into ordinary sessions) to the opus tier's model, and passes the advisor as a session agent (`--agents`, from
`~/.config/ali-tryout/claude-gw-agents.json`, written by `configure.py`) with `model: opus`; a session agent takes
precedence over the user's agent of the same name. Change the table, run `install.sh` again.

## Why a separate launcher

One Claude Code session talks to one endpoint with one credential. Plain `claude` signs in to Anthropic with the
subscription, and that endpoint serves Claude models only; a gateway would bill Claude per token through an API
key instead. So the plan's models run in `claude-gw`, beside plain `claude`, not inside it. The same holds, for
the key, in the other harnesses: it stays in `~/.config/ali-tryout/litellm.key` (mode 600) and is read at launch,
never put in a command line, an `argv` or a config file. opencode reads it with `{file:...}`, pi and goose through a
`cat` command, Crush through `$(cat ...)` in its `crushrc`, and `dsh-ali` and `qwen-ali` export it as
`ALI_TRYOUT_KEY` for the one process (dsh's `apiKeyEnv`, Qwen Code's `envKey`). Tools started from those two
inherit that variable (a shell command the agent runs can read it).

## Setup

1. LiteLLM (once, on the mini): the `ali-*` aliases in `infra/litellm/config.yaml` (generated from
   `models.json`), deployed with a restart; the key `ali-tryout` (models `ali-*` only) in
   `~/ali-tryout-litellm.key` on the mini, mode 600.
2. Install the harnesses you want to try (`install.sh` installs none; a missing one is skipped with a message).
3. Each machine: `infra/ali-tryout/install.sh` from a checkout of this repo. It prints `HTTP 200` when the key works.
   The key is read over ssh from the mini; how depends on the account the machine reaches:
   - the operator account (the X3: `homelab-mini`): `install.sh` with no arguments;
   - the operator account by key flags (a laptop, per `docs/recipes/agent-access.md`):
     `ALI_SSH_OPTS="-i ~/.ssh/homelab_mini -o IdentitiesOnly=yes" install.sh markodragoljevic@homelab`;
   - the `claude` account (`homelab-claude`): `install.sh homelab-claude /Users/claude/ali-tryout-litellm.key`,
     once the operator has put that copy there (owner `claude`, mode 600, as the other agent copies in
     `agent-access.md`): on the mini, `sudo install -o claude -g staff -m 600 ~/ali-tryout-litellm.key
     /Users/claude/ali-tryout-litellm.key`. Any agent session on the mini can then use the plan's quota.
   Install a harness later, or upgrade pi (its subagent extension is symlinked from pi's install directory), and run
   `install.sh` again.

## Running each

- `claude-gw` (or `claude-gw ali-glm-53`): Claude Code, `/model` lists the plan's models only.
- `opencode`, then pick a model under "Alibaba token plan"; ask the primary agent to "use the ali-reviewer subagent".
- `pi --model alibaba/ali-deepseek-v4-pro`; "use the subagent tool with agent ali-planner to ...". A chain or parallel
  run is the extension's `tasks` and `chain` modes (its README, in pi's `examples/extensions/subagent/`).
- `dsh-ali` (the Web UI at `http://127.0.0.1:3080`) or `dsh-ali headless "task"`; the plan's provider "Alibaba token
  plan" is the default model, and the model picker lists the 15 models. dsh has a general `subagent` tool, but no
  named roles from config were found in its docs.
- `qwen-ali` (or `qwen-ali -m ali-glm-53`); "use the ali-reviewer subagent"; `/agents manage` lists them.
- `crush` (or `crush run "task"`); the provider is "Alibaba token plan (homelab LiteLLM)". Crush has no subagent roles.
- `goose-ali` (or `goose-ali run -t "task"`); ask it to "use the ali-reviewer recipe as a subagent".

## Expected notices

- `claude-gw` prints `[claude-code:unrecognized_model]` (Claude Code does not know the alias; it runs anyway), that
  claude.ai connectors are disabled (the session is not signed in to claude.ai; plain `claude` keeps them), and,
  in auto mode, a note that its permission classifier's requests stay billed as before.
- Headless runs of opencode and pi wait on stdin: add `< /dev/null`.
- dsh sends session telemetry upstream by default (`DSH_TELEMETRY_MODE`, `FEEDBACK_ONLY` in its default profile);
  `dsh-ali` does not change that.

## Verified and not verified

The first three harnesses were installed and smoke-tested on the X3 and the MacBook Pro earlier on 2026-12-04 (one prompt each).
The additions of this change were verified the same day on the X3, in a temporary `HOME`, with the installed binaries (the plan's key through the mini's
LiteLLM): `claude-gw` with the operator's own `advisor.md` (`model: fable`) present ran the advisor on `ali-qwen4-max`
through the session agent; `qwen-ali` answered a prompt, and its `ali-explore` subagent's requests went to
`ali-deepseek-v41-flash` (the OpenAI log shows the model); pi's `subagent` tool ran `ali-explore` (its model is passed
as `--model` by the extension's code, not seen in the output); `dsh --dump-config --patch` composed the overlay with
the provider and default model; `crush models` listed the 15 `alibaba-plan/*` models from the generated `crushrc`;
`configure.py` ran twice against a temporary `HOME` without duplicating entries.

Then `install.sh` ran on the X3 for real (exit 0, `LiteLLM with this key: HTTP 200`), and each harness was checked
against the record of which model answered:

- claude-gw: the `tester` subagent ran on `ali-qwen38-flash` (the haiku tier; Claude Code's
  `unrecognized_model` line names it for `agent:custom:tester`).
- opencode: a primary agent on `ali-qwen37-plus` delegated to `ali-explore`, whose child session ran on
  `ali-deepseek-v41-flash` (opencode's session database). `opencode run --agent ali-explore` does not show this: a
  subagent-mode agent run directly keeps the session's model. `ali-planner`, told to create a file, had only `glob`,
  `grep`, `read` and `subagent` and wrote nothing.
- pi: the `subagent` tool ran `ali-explore` on `alibaba/ali-deepseek-v41-flash` (the child's messages in
  `pi --mode json`); `ali-planner`, told to create a file, had no write or shell tool and wrote nothing.
- Qwen Code: `ali-planner`, told to create a file, had `read_file`, `grep_search`, `glob` and `agent` only and wrote
  nothing. An existing `~/.qwen/settings.json` (a temporary `HOME` with the user's own `openai` route, a stale
  `ali-*` entry and other settings) kept everything but the stale entry, twice in a row.
- dsh: `dsh-ali headless` answered on provider `alibaba`, model `ali-qwen37-plus` (its session log).
- Crush: `crush run` answered on `ali-qwen37-plus` through `alibaba-plan` (its `.crush/crush.db`).

Two faults those checks found are fixed in `configure.py`. The dsh overlay named a module path the package does not
export (`dsh --dump-config` accepted it, a boot did not): it now adds the `alibaba` route to the `providers` of the
`llm-pi-ai` entry every shipped profile mounts. In opencode a `shell` denial does not cover an MCP server's tools (the
planner wrote a file through lean-ctx's shell), so a role without bash now gets every action denied and its own
tools allowed back.

On the MacBook Pro (same day, by the laptop session): Qwen Code, Crush, goose and `dsh-ali headless` each answered a
prompt, goose through its custom provider on `ali-qwen37-plus`. pi's `subagent` tool ran `ali-explore` on
`alibaba/ali-deepseek-v41-flash` with both pis there (npm under nvm, 0.80.2, and Homebrew, 0.87.1); `install.sh` links
the extension from the npm one, found past a cmux shim that comes first on `PATH`. opencode there is 1.18.33, which
reads a `permission:` map keyed by tool name and ignores 2.x's `permissions:` list (the planner wrote a file and ran
bash under the list); `configure.py` reads `opencode --version` and writes the map for 1.x. With the map,
`ali-planner` was offered no write, edit or bash tool, wrote nothing and still read files; `ali-explore` ran on
`ali-deepseek-v41-flash`. That was with oh-my-openagent parked (its `plugin` entry taken out of `opencode.json`, backup
`opencode.json.bak-omo-20261204`): it runs the operator's Claude Code hooks, and `subagent-model-guard` denied every
opencode subagent call, since opencode's tool has no `model` field.

Not verified:

- The roles that have bash (advisor, reviewer, explore) can write through the shell in every harness; "read-only" is
  their prompt, not a permission.
- goose recipes as subagents (`delegate` with a recipe's `settings.goose_model`), and goose's tool limits (a recipe
  has none; "read-only" is in the prompt).
- dsh's `subagent` tool.
- opencode 1.x: the permission maps of the six roles other than the planner, and a planner call to `ali-advisor`.
- opencode subagents with oh-my-openagent enabled (blocked by the operator's `subagent-model-guard`, see above).

## Cost and limits

$0 a call in LiteLLM (subscription); the plan's quota is the limit, and the chat bake-off's graders and
`assistant-cloud` draw on the same plan.

Input ceilings are measured per model, not assumed. Probing the gateway on 2026-12-15 with payloads past every
plausible window returns its own validation error (`code: InvalidParameter`, `Range of input length should be
[1, N]`) *before* it generates, so a probe bills nothing and `N` is the gateway's number, not a guess. There are
three tiers, not one:

| Verified input ceiling | Models |
| --- | --- |
| 983,616 | the six qwen models and `ali-auto`, the router alias |
| 1,000,000 | `ali-deepseek-v4-pro`, `-v4-pro-0813`, `-v4-flash-0731` |
| 1,048,576 | `ali-glm-54`, `-glm-53`, `-glm-52`, `ali-deepseek-v41-flash`, `-v41-flash-1017` |

Those numbers live in `models.json` as each model's `context`, and `configure.py` is the only thing that turns
them into harness settings: it declares `contextWindow = context` and `maxTokens = 65536` in every harness it
writes (opencode, pi, dsh, Qwen Code, Crush), so a request stays 65,536 tokens inside its model's ceiling on
every tier at once — message budgets 918,080 / 934,464 / 983,040. Claude Code takes one window per process
while `/model` can switch tiers mid-session, so `claude-gw` exports the smallest, 983,616, written to
`~/.config/ali-tryout/env` as `max_context`.

Two rules follow from the probing, both in `models.json`'s `_context` note: never read a ceiling off a prompt the
gateway *accepted* (tokenizers differ per model — one character payload measured 782k–872k tokens across the
plan), and never guess high for a model with no `context`, because a harness treats the value as a request ceiling
and falls back to `configure.py`'s conservative `CONTEXT` instead. `maxTokens` is our policy, not the gateway's:
it accepted 2,097,152. Reasoning, text and tool-call JSON share that one budget, and 16,384 killed two turns to
reasoning alone — which is why it is 65,536 now.

The 65,536 ask is reachable, measured streaming on 2026-12-16: `ali-deepseek-v41-flash` returned exactly 65,536
completion tokens in 208s and `ali-qwen38-flash` the same in 690s, both `finish_reason: length`. The other two
stopped on their own well under it — `ali-qwen38-max` at 26,141 with 96,384 reasoning characters behind 42
characters of content, which is the shared budget spent on reasoning exactly as 16,384 did, and `ali-glm-54` at
1,008. So the ceiling is not the binding constraint; a model's own appetite for reasoning is.

One gateway limit does bite: those `ali-*` routes set `timeout: 600` (`infra/litellm/config.yaml`), and
`ali-qwen38-flash`'s 690s run exceeds it. A full-budget request on that model therefore cannot complete
non-streaming through this gateway, though streaming harnesses are unaffected because chunks keep the connection
warm. Raising the route timeout is a `infra/litellm` change, not an `ali-tryout` one, and it is shared with the
chat bake-off's graders — so it is noted here rather than made.
