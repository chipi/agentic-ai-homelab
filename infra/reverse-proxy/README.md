# reverse-proxy — one tailnet node per service

Caddy with the Tailscale plugin (`Dockerfile`, image `caddy-tailscale:local`). Every
`bind tailscale/<name>` block in the `Caddyfile` registers `<name>.tail6d0ed4.ts.net` as its own
tailnet node with a real Tailscale certificate: no published host ports, no domain, no CA to trust.
Backends are reached over each stack's Docker network, so `docker-compose.yml` joins those networks.
See [ADR-0006](../../docs/adr/ADR-0006-mac-mini-observability-provisioning.md) ("Implementation update").

Two Caddys since ADR-0016 wave 3, each a different set of names; a name is one tailnet node, so the two must
never serve the same name:

| Where | Caddyfile | Override | Names | Backends |
|---|---|---|---|---|
| svc-1 (`/srv/deploy/agentic-ai-homelab`) | `Caddyfile` | `docker-compose.svc-1.yml` | 25, with Close Listening's stage (`stage-cl`, `stage-cl-ops`, `stage-cl-control`, `stage-cl-mcp`, `stage-cl-obs`), fintel's (`stage-fintel`) and Bathys's (`stage-bathys`), ADR-0017: Grafana, VictoriaMetrics/Logs/Traces, LiteLLM, Langfuse, GlitchTip, umami, n8n, second-brain, flotilla, the hub, SearXNG, translate, the four eval catalogs | ports on svc-1's tailnet address (18000-18099), so it joins no stack's network |
| the mini | `Caddyfile.mini` | `docker-compose.mini.yml` | 3: homeassistant, evals, compare | containers on the mini, by name, over their networks |

- Needs `TS_AUTHKEY` (reusable, tagged `tag:homelab-svc`) in `.env` (gitignored) on each box.
- Each node's identity and certificate live in the `caddy_config` and `caddy_data` volumes
  (`/config/tsnet-caddy-<name>`). Moving a name to the other box means copying its `tsnet-caddy-<name>` directory
  with both Caddys stopped, then deleting it on the old box.
- `flotilla-hosts` moved to svc-1 on 2026-12-24 and lives in [`infra/flotilla-front`](../flotilla-front/README.md).
- Remote senders must use these TLS nodes, never raw ports:
  [observability endpoints](../../docs/recipes/observability-endpoints.md).

Run in place, in this directory:

```sh
docker compose -f docker-compose.yml -f docker-compose.svc-1.yml up -d   # on svc-1
docker compose -f docker-compose.yml -f docker-compose.mini.yml up -d    # on the mini
```

After a Caddyfile change, restart the container on that box (`docker restart caddy`); do not only reload it. On
2026-12-23 a reload left prod's long-lived connections on GlitchTip's old route, and public telemetry ingest for
closelistening and orrery returned 502 from 21:53 to 22:00:40Z.
