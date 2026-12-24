# svc1-forward: the mini's old ports, forwarded to svc-1

nginx stream forwards on the mini, for callers that still use the ports of services that moved to svc-1
([ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md) wave 2). They run on the default bridge, because
the mini's Docker has no free subnet for a network of their own.

| On the mini | Goes to | Callers |
|---|---|---|
| `0.0.0.0:4000` | Langfuse | prod's LiteLLM (`LANGFUSE_HOST=http://homelab:4000`) |
| `127.0.0.1:8090` | GlitchTip | the mini's LiteLLM `SENTRY_DSN` (via `host.docker.internal`), the glitchtip resolve-stale and sourcemaps scripts, mini-metrics `service_up` probes |
| `127.0.0.1:3001` | umami | the old `:3001` callers |

- Start one in its service's window, after the mini's own copy has stopped and freed the port:
  `docker compose -p svc1-forward up -d glitchtip` (or `langfuse`, `umami`).
- Remove this folder's containers when those callers use the tailnet names (wave 3, when Caddy moves).
