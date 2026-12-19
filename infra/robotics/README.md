# robotics — the DGX's robotics training slot

GPU training for the Microduck robot (GPU mode `robotics` in
[`../dgx/bin/gpu-mode-swap.sh`](../dgx/bin/gpu-mode-swap.sh); one GPU owner at a time).

- `microduck/prepare.sh [PROJECT] [REF]`: run as `ops` on the DGX; checks out
  `/opt/robotics/<project>` at its reviewed pin (`microduck_rl`, Pollen Robotics' walker, or
  `microduck-nav`, obstacle avoidance) and prepares the cache folder. Idempotent; never touches a
  running training container.
- `microduck/docker-compose.yml`: the `robotics-train` container; it trains the project named by
  `ROBOTICS_PROJECT` in `.env`.

How to run a training: [robotics-training recipe](../../docs/recipes/robotics-training.md).
