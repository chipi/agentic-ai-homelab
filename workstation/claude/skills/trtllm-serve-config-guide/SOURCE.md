# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/trtllm-serve-config-guide` at
commit `9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go). Licence: Apache-2.0 (NVIDIA; see
`skill-card.md`). Not installed with NVIDIA's `npx skills add`. No scripts; `evals/files/` holds a small
TensorRT-LLM excerpt its evals read.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Before using it here

- It answers from a TensorRT-LLM checkout (`examples/configs/database/lookup.yaml`, `database.py`, the
  deployment guides). None was found under `/work` or `~/projects` on the X3 (2026-12-20; the DGX not
  checked); cloning one is a scope decision.
- It covers `trtllm-serve` single-node serving. The DGX serves with vLLM; this matters only for a
  TensorRT-LLM comparison. Its checked-in configs are for B200 and H200, not the Spark's GB10: any GB10
  config it produces is an interpolation, which it labels unverified.
