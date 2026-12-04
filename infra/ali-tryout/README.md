# ali-tryout — the Alibaba token plan's models in coding harnesses

The operator's Alibaba token plan (a subscription, `DASHSCOPE_API_KEY_BAKEOFF` on the mini) serves 14 chat models
and an `auto` router. This folder makes all of them usable in three coding harnesses, on the X3 and on a laptop,
for trying models out (operator 2026-12-04):

- `claude-gw`: Claude Code pointed at the mini's LiteLLM, its `/model` picker listing only the plan's models.
  Plain `claude` stays on the Anthropic subscription. The previous `claude-gw` (the coding bake-off's 13 models,
  several on pay-per-token APIs) is kept as `claude-gw-bakeoff`.
- opencode: a provider `alibaba` (the existing `homelab` provider is left as it is).
- pi: a provider `alibaba` in `~/.pi/agent/models.json`.

| File | What |
|---|---|
| `models.json` | the one list: LiteLLM alias, the plan's model name, label; the default |
| `install.sh` | per machine: fetch the key from the mini, write the three harnesses' config, install `claude-gw` |
| `configure.py` | the config writer `install.sh` runs (backs each harness file up as `*.bak-ali-tryout` first) |
| `claude-gw`, `restore_model.py` | the launcher and its guard for plain `claude`'s default model, symlinked into `~/.local/bin` and `~/.config/ali-tryout` (a `git pull` updates them; a model list change needs `install.sh` again) |

## Why a separate launcher

One Claude Code session talks to one endpoint with one credential. Plain `claude` signs in to Anthropic with the
subscription, and that endpoint serves Claude models only; a gateway would bill Claude per token through an API
key instead. So the plan's models run in `claude-gw`, beside plain `claude`, not inside it.

## Setup

1. LiteLLM (once, on the mini): the `ali-*` aliases in `infra/litellm/config.yaml` (generated from
   `models.json`), deployed with a restart; the key `ali-tryout` (models `ali-*` only) in
   `~/ali-tryout-litellm.key` on the mini, mode 600.
2. Each machine: `infra/ali-tryout/install.sh` from a checkout of this repo. It prints `HTTP 200` when the key works.
   The key is read over ssh from the mini; how depends on the account the machine reaches:
   - the operator account (the X3: `homelab-mini`): `install.sh` with no arguments;
   - the operator account by key flags (a laptop, per `docs/recipes/agent-access.md`):
     `ALI_SSH_OPTS="-i ~/.ssh/homelab_mini -o IdentitiesOnly=yes" install.sh markodragoljevic@homelab`;
   - the `claude` account (`homelab-claude`): `install.sh homelab-claude /Users/claude/ali-tryout-litellm.key`,
     once the operator has put that copy there (owner `claude`, mode 600, as the other agent copies in
     `agent-access.md`): on the mini, `sudo install -o claude -g staff -m 600 ~/ali-tryout-litellm.key
     /Users/claude/ali-tryout-litellm.key`. Any agent session on the mini can then use the plan's quota.

Try: `claude-gw` (or `claude-gw ali-glm-53`), `opencode` then pick a model under "Alibaba token plan",
`pi --model alibaba/ali-deepseek-v4-pro`.

## Expected notices

- `claude-gw` prints `[claude-code:unrecognized_model]` (Claude Code does not know the alias; it runs anyway), that
  claude.ai connectors are disabled (the session is not signed in to claude.ai; plain `claude` keeps them), and,
  in auto mode, a note that its permission classifier's requests stay billed as before.
- Headless runs of opencode and pi wait on stdin: add `< /dev/null`.

Installed and smoke-tested 2026-12-04 on the X3 and the MacBook Pro (one prompt each in claude-gw, opencode, pi;
the other models answered one call each through LiteLLM on the mini).

## Cost and limits

$0 a call in LiteLLM (subscription); the plan's quota is the limit, and the chat bake-off's graders and
`assistant-cloud` draw on the same plan. Context is set to 131,072 tokens for every model; not checked per model.
