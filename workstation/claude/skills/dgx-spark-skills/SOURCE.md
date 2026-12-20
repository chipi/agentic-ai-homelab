# Source

Copied unchanged from [NVIDIA/skills](https://github.com/NVIDIA/skills) `skills/dgx-spark-skills` at commit
`9ff0dca919ab638204b82ecafdfb011d075d10e5` (2026-12-20, operator's go), version 0.1.5. Licence: CC-BY-4.0 AND
Apache-2.0 (NVIDIA; see `skill-card.md`). Reviewed before copying: two scripts, both read-only or writing only their
own output (`references/identify-spark-system/scripts/identify-spark-system.py`,
`references/get-spark-support/scripts/redact-support-text.py`). Not installed with NVIDIA's `npx skills add`.

To update: copy the folder again from a newer commit, review the diff, and change the commit id here.

## Running its helper against the DGX

The skill assumes it runs on the Spark itself. From the X3, ship the workflow folder over SSH to a temp dir and
run it there (read-only; the temp dir is removed):

```bash
SRC=workstation/claude/skills/dgx-spark-skills/references/identify-spark-system
tar -C "$SRC" -cf - scripts references | ssh ops@dgx-llm-1 '
  d=$(mktemp -d); trap "rm -rf $d" EXIT; tar -x -C "$d"
  python3 "$d/scripts/identify-spark-system.py" --systems-file "$d/references/spark-systems.yaml"'
```

First run, 2026-12-20: NVIDIA DGX Spark Founders Edition (matched on `/opt/nvidia/dgx-oobe-customizations/customize.json`),
`aarch64`, 20 logical cores, 130,663,231,488 bytes unified memory, one 4 TB Samsung NVMe, no warnings.
