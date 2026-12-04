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
2. Each machine: `infra/ali-tryout/install.sh` from a checkout of this repo (argument: the mini's ssh host, default
   `homelab-mini`). It prints `HTTP 200` when the key works.

Try: `claude-gw` (or `claude-gw ali-glm-53`), `opencode` then pick a model under "Alibaba token plan",
`pi --model alibaba/ali-deepseek-v4-pro`.

## Cost and limits

$0 a call in LiteLLM (subscription); the plan's quota is the limit, and the chat bake-off's graders and
`assistant-cloud` draw on the same plan. Context is set to 131,072 tokens for every model; not checked per model.
