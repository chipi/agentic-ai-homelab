# OptiPlex collector (ci-1, svc-1)

What the two OptiPlex boxes need recorded, sent to the mini over the tailnet with the same series names
as the X3 and the DGX (`instance` = the box's hostname, `cluster="homelab"`, `env="operations"` on logs):

| Signal | Source |
|---|---|
| CPU, memory, disk, memory/CPU/IO pressure (PSI) | `prometheus.exporter.unix` (`job="integrations/unix"`; no `drm`, these boxes have no GPU) |
| Journal lines of priority warning and worse, every unit and the kernel | `loki.source.journal` (`job="journal"`, `service` = the systemd unit) |
| Container stdout and stderr from the system engine (svc-1's services; ci-1's system engine runs none) | `loki.source.docker` (`container`, `service` = the name without compose's replica suffix, `environment="operations"`), with the log standard's key redaction and trace id |
| The CI runners' sync log, on a CI box | `loki.source.file` (`job="ci-runner-sync"`) |

Not shipped by Alloy: the full journal (it stays on the box, capped at 1 GB by `bootstrap.sh`). The runner series (`x3_ci_*{box}`), unit health (`service_up{box}`), the container inventory and kernel
storage errors are pushed every minute by `infra/optiplex/optiplex-host.sh` (`optiplex-host.timer`).

## Install

`infra/optiplex/bootstrap.sh <ci-1|svc-1>` does it: Alloy v1.17.0 (the fleet's version, from the release
zip, SHA256SUMS-verified) into `/opt/alloy-1.17.0`, linked as `/opt/alloy`, and this directory's unit linked
into systemd. It is a **system** service (`DynamicUser`, groups `systemd-journal` for the journal and `docker`
for the container logs), unlike
the X3's user unit. The unit and config are read from the deploy checkout `/srv/deploy/agentic-ai-homelab`
(on `main`), so `git -C /srv/deploy/agentic-ai-homelab pull --ff-only && sudo systemctl restart
alloy-optiplex` deploys a change. The instance label comes from the unit (`ALLOY_INSTANCE=%H`, the hostname),
so one config serves both boxes.

Check: `curl -s 127.0.0.1:12346/-/ready` on the box, and in Grafana `up{instance="ci-1"}`.
Undo: `sudo systemctl disable --now alloy-optiplex`, then remove `/etc/systemd/system/alloy-optiplex.service`.
