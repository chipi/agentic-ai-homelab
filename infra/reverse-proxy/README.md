# reverse-proxy — one tailnet node per service

Caddy with the Tailscale plugin (`Dockerfile`, image `caddy-tailscale:local`). Every
`bind tailscale/<name>` block in the `Caddyfile` registers `<name>.tail6d0ed4.ts.net` as its own
tailnet node with a real Tailscale certificate: no published host ports, no domain, no CA to trust.
Backends are reached over each stack's Docker network, so `docker-compose.yml` joins those networks.
See [ADR-0006](../../docs/adr/ADR-0006-mac-mini-observability-provisioning.md) ("Implementation update").

- Nodes: Grafana, GlitchTip, Umami, Langfuse, LiteLLM, the hub, VictoriaMetrics/Logs/Traces and the
  eval catalogs (the `Caddyfile` is the list).
- `flotilla-hosts.serve.json`: the flotilla UI's tailnet serve config.
- Needs `TS_AUTHKEY` (reusable, tagged `tag:homelab-svc`) in `.env` (gitignored).
- Remote senders must use these TLS nodes, never raw ports:
  [observability endpoints](../../docs/recipes/observability-endpoints.md).

Run in place on the mini: `docker compose up -d --build` in this directory.
