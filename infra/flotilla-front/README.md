# flotilla-front: flotillad's UI on svc-1, for the mini's Caddy

flotillad runs on internal Docker networks only (flotilla's ADR-0014), so it publishes no port. When flotilla moved to
`svc-1` ([ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md) wave 2) its UI kept its name,
`https://flotilla.tail6d0ed4.ts.net`, served by the mini's Caddy, which proxies to this front:
one nginx container on `flotilla_ui` and its own bridge network, publishing `100.108.94.75:18050` and proxying to
`flotillad:8486`. The eval catalogs' fronts are the same pattern (`infra/evh-serve/docker-compose.front.yml`).

- Start it after flotilla's `deploy.sh` has created `flotilla_ui` on `svc-1`:
  `cd /srv/deploy/agentic-ai-homelab/infra/flotilla-front && docker compose -p flotilla-front up -d`.
- The Host header passes through unchanged: flotillad answers only its `ui_host`.
- The upstream resolves per request, so a redeployed flotillad needs no restart here.
- The tailnet policy lets only the mini's Caddy reach svc-1's 18000-18099 (`tag:svc-host`).

## flotilla-hosts

`flotilla-hosts` is a Tailscale node in the same compose: TCP 8487 to `flotillad:8487` (serve config
`flotilla-hosts.serve.json`). It moved from `infra/reverse-proxy` on 2026-12-24 with its state volume
`reverse-proxy_flotilla_hosts_state`, copied from the mini, so it kept its identity and name. `TS_AUTHKEY` is in this
folder's `.env`. The volume stays on the mini as the rollback until 2026-12-30.
