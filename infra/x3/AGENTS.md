# AGENTS.md — infra/x3 (the X3 workstation as a deployment surface)

The X3 (`omarchy`, 100.92.54.65) is the operator's workstation and the third deployment surface,
next to the mini and the DGX (RFC-0008). It runs the local assistant model; the eval harness uses
the same box for its own runs.

- **2026-12-07: the `ollama` and `llama-vision` units are stopped and disabled.** the X3's GPU failed (amdgpu SMU init fails at boot; it boots with `nomodeset` and has no GPU), so `ollama` and `llama-vision` were stopped and disabled. To restore them once the GPU works: `systemctl --user link <the unit file in infra/x3/>` and `systemctl --user enable --now <unit>`. The image reader moved to the DGX (llama-vision, `infra/vllm/vision`, :8006, GPU mode prod only; LiteLLM's `vision` falls back to `vision-cloud` in other modes), and Chat's `assistant` now goes to the DGX prod-vllm, then `assistant-cloud`.
- **Deploy from `~/deploy/agentic-ai-homelab`, a checkout on `main`, never from `/work/...`.**
  `/work/agentic-ai-homelab` is the dev tree (branches, uncommitted edits). Every unit here and the
  X3 collector are linked from the deploy checkout: `git -C ~/deploy/agentic-ai-homelab pull
  --ff-only` + a restart deploys a change. Recipe: `docs/recipes/x3-deploy.md`.
- **User units only** (`systemctl --user`, linger is on). No root on this box for our services;
  the operator runs the few `sudo` steps (ufw, `tailscale serve`) by hand. **The one exception:
  the staging engine** (ADR-0013; built for robotics-lab, now Outpost, whose cut-over was withdrawn 2026-12-20): `containerd-staging` and `docker-staging` system units, the
  `robotics-staging-deploy` script and its sudoers rule, installed by the operator with
  `x3-staging-engine-setup.sh`. Agents reach staging only through `sudo -n robotics-staging-deploy`, and
  `up`/`rollback` only with the operator's go (`docs/recipes/x3-staging-engine.md`).
- **One Ollama on this box: the `ollama` unit** (operator, 2026-11-19; it was `ollama-assistant`). The eval harness's ad-hoc
  `ollama serve` on `127.0.0.1:11434` (a long-job since 2026-10-30, no model call after 11-03) was
  stopped and its long-job files deleted that day. Don't start a second `ollama serve`: anything that
  needs a local model uses it (`100.92.54.65:11435`, or LiteLLM's `assistant` alias). The assistant's model holds
  ~25 GB of the 62 GiB of GPU memory (GTT) and keeps one model loaded (`OLLAMA_MAX_LOADED_MODELS=1`), so a
  request for another model swaps the assistant's model out until the next call reloads it. Phase 1
  measured gpt-oss:120b beside the assistant: 37% CPU offload and swap 16 → 41 GB. A test of a model over
  ~35 GB is the operator's call.
- **The second local backend: the `llama-server` unit** (llama.cpp 1.1.1, Vulkan build, operator's go
  2026-12-04). It serves the same model file as Ollama on `100.92.54.65:11436`, as the next step after
  Ollama in LiteLLM's chat route (`docs/reference/x3-chat-model.md`).
  - **Stopped and disabled since 2026-12-04 (operator):** the X3 ran out of memory (123 of 124 GB used, a
    bake-off run killed), and other agents need memory too. The chat route's order-2 step now fails over to
    the DGX at once. Which of Ollama and llama-server stays is decided at the end of the chat bake-off
    (RFC-0013); only one will. To bring it back: `systemctl --user link` the unit from `~/deploy`, then
    `enable --now` (docs/recipes/x3-deploy.md).
  - Upgrading llama.cpp, like Ollama, names the version in the unit and is the operator's call.
- **One model at a time for model tests (operator, 2026-12-04).** A bake-off or any model test runs one model
  on the X3 at a time: to test another model, the one loaded is swapped out first, never loaded beside it.
  Ollama enforces it for itself (`OLLAMA_MAX_LOADED_MODELS=1`).
- **The image reader: the `llama-vision` unit** (gemma4:12b, `100.92.54.65:11437`, 2026-12-04), behind LiteLLM's `vision`
  alias. With it the three servers hold ~59 of the 62 GiB GTT: a further model test on the X3 needs one of them
  stopped first.
- **Ollama upgrades are the operator's call.** The unit runs `~/.local/opt/ollama-<version>` and names
  the version; the eval harness's results were measured on it, so ask first.
- **Ports 11435 (Ollama), 11436 (llama-server) and 11437 (llama-vision, 2026-12-04) are the only ones open to the tailnet**
  for our services, and only `tag:homelab-host` may reach them (chipi/infra `tailscale/policy.hujson`). Don't publish another port without the
  ACL and ufw change being agreed.
- `assistant-ui-eval/` is the throwaway UI comparison (RFC-0008 phase 3); it runs from the dev
  tree and is removed after the decision.
