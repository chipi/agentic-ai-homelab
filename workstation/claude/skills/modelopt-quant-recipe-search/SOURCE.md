# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/modelopt-quant-recipe-search` at
commit `9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go). Licence: Apache-2.0 (NVIDIA; see
`skill-card.md`). Not installed with NVIDIA's `npx skills add`. No scripts.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Before using it here

- It plans a quantization recipe search and hands execution to `modelopt-ptq`, `modelopt-deployment`,
  `modelopt-evaluation`, `modelopt-launching-evals`, `modelopt-monitor` and `modelopt-compare-results`. None
  of those is in NVIDIA/skills at this commit and none is installed here; where they live is not verified.
- It needs a benchmark set and a BF16/FP16 baseline for every candidate (default rule: each benchmark within
  1 point of the baseline). Every candidate costs DGX time: check `gpu-mode` and get the operator's go.
