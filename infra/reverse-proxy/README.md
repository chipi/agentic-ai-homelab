# reverse-proxy — one tailnet node per service

Caddy with the Tailscale plugin (`Dockerfile`, image `caddy-tailscale:local`). Every
`bind tailscale/<name>` block in the `Caddyfile` registers `<name>.tail6d0ed4.ts.net` as its own
tailnet node with a real Tailscale certificate: no published host ports, no domain, no CA to trust.
Backends are reached over each stack's Docker network, so `docker-compose.yml` joins those networks.
See [ADR-0006](../../docs/adr/ADR-0006-mac-mini-observability-provisioning.md) ("Implementation update").

- Nodes: Grafana, GlitchTip, Umami, Langfuse, LiteLLM, the hub, VictoriaMetrics/Logs/Traces and the
  eval catalogs (the `Caddyfile` is the list).
- `flotilla-hosts` moved to svc-1 on 2026-12-24 and lives in [`infra/flotilla-front`](../flotilla-front/README.md).
- Since ADR-0016 wave 2, the Caddyfile proxies glitchtip, langfuse, umami, n8n, second-brain and flotilla to ports
  on svc-1 (18050-18065).
- Needs `TS_AUTHKEY` (reusable, tagged `tag:homelab-svc`) in `.env` (gitignored).
- Remote senders must use these TLS nodes, never raw ports:
  [observability endpoints](../../docs/recipes/observability-endpoints.md).

Run in place on the mini: `docker compose up -d --build` in this directory.

After a Caddyfile change, restart the container (`docker compose restart caddy`); do not only reload it. On
2026-12-23 a reload left prod's long-lived connections on GlitchTip's old route, and public telemetry ingest for
closelistening and orrery returned 502 from 21:53 to 22:00:40Z.
