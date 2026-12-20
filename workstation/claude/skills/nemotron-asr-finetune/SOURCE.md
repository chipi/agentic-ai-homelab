# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/nemotron-asr-finetune` at commit
`9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go), skill version 1.3.0. Licence: Apache-2.0
(NVIDIA; see `skill-card.md`). Not installed with NVIDIA's `npx skills add`.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Reviewed before copying

- `scripts/main.py`: standard library only; routes a prompt to a reference file and prints JSON. No file or
  network access.
- `scripts/link-nemo-subskill.sh`: **writes** `~/.claude/skills/nemo-speech-asr-finetune` (a symlink into a
  NeMo Speech checkout) and `~/.claude/skills/.nemo-speech-asr-finetune.repo-root`. `workstation/install.sh`
  owns that folder: do not run it, or `npx skills add NVIDIA-NeMo/Speech ...`, without the operator's go.

## Before using it here

The skill targets NVIDIA's Riva/NeMo ASR models (Parakeet, Canary). Close Listening transcribes with
faster-whisper on the DGX (podcast_scraper `config/profiles/prod_dgx_full.yaml`:
`deepdml/faster-whisper-large-v3-turbo-ct2`). Its method (cheapest rung first: word boosting, then an n-gram LM, then
fine-tuning; normalised WER on a domain set plus a forgetting check) applies; its commands do not without a
model change. Self-hosted Riva needs an NVIDIA AI Enterprise entitlement; the cloud path sends audio to
build.nvidia.com.
