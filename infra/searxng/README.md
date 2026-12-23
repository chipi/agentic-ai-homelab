# SearXNG — web search for the chat route

The search backend for the chat model's web browsing (use case C4 in
[the X3 chat model reference](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/reference/x3-chat-model.md);
operator 2026-12-04: self-hosted and free). SearXNG asks public engines (DuckDuckGo, Google and
others), merges their results and answers with JSON. It holds no account, key or state.

| | |
|---|---|
| Host | `svc-1` (since 2026-12-23, [ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md) wave 1; the mini before) |
| Address | `https://searxng.tail6d0ed4.ts.net` (the mini's Caddy) → `100.108.94.75:18001` on `svc-1` |
| API | `GET /search?q=<query>&format=json`, giving `results[]` with `title`, `url`, `content`, `engine` |
| Health | `GET /healthz` |
| Config | `settings.yml` (defaults plus the JSON format, no limiter); the secret is in `.env` |

## Deploy (on `svc-1`)

```bash
cd /srv/deploy/agentic-ai-homelab/infra/searxng
(umask 077; printf 'SEARXNG_SECRET=%s\nSEARXNG_LISTEN=100.108.94.75\nSEARXNG_PORT=18001\n' "$(openssl rand -hex 32)" > .env)   # once
docker compose up -d
curl -s 'https://searxng.tail6d0ed4.ts.net/search?q=test&format=json' | jq '.results | length'
```

Callers use `https://searxng.tail6d0ed4.ts.net`; the tailnet policy lets only the mini (its Caddy) reach `svc-1`'s
port. Elsewhere the compose listens on `127.0.0.1:8095` by default. The mini's stopped `searxng` container is the
rollback until 2026-12-30: `docker start searxng` there, and point the Caddyfile back at `searxng:8080`.

## Limits

- **Results depend on the public engines.** They throttle or block a busy instance. The response's
  `unresponsive_engines` names the ones that failed. First test, 2026-12-04: 28 results, from
  DuckDuckGo and Google, none unresponsive.
- **No limiter, no image proxy:** this is not a public instance. Do not publish its port to the internet.
- **Only the search.** Fetching and reading a page is the caller's tool (a chat UI's web loader, or an
  agent's fetch tool).

## Upgrade

The image is pinned by tag and digest in `docker-compose.yml`. To upgrade: pick a newer
`searxng/searxng` tag, take its digest from Docker Hub, change both, run `docker compose up -d`, and
re-run the check above.
