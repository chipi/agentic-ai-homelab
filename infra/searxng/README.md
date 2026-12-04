# SearXNG — web search for the chat route

The search backend for the chat model's web browsing (use case C4 in
[the X3 chat model reference](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/reference/x3-chat-model.md);
operator 2026-12-04: self-hosted and free). SearXNG asks public engines (DuckDuckGo, Google and
others), merges their results and answers with JSON. It holds no account, key or state.

| | |
|---|---|
| Host | the mini, beside n8n |
| Address | `127.0.0.1:8095` on the mini; `http://searxng:8080` on the `searxng` Docker network |
| API | `GET /search?q=<query>&format=json`, giving `results[]` with `title`, `url`, `content`, `engine` |
| Health | `GET /healthz` |
| Config | `settings.yml` (defaults plus the JSON format, no limiter); the secret is in `.env` |

## Deploy (on the mini)

```bash
cd ~/agentic-ai-homelab/infra/searxng
(umask 077; printf 'SEARXNG_SECRET=%s\n' "$(openssl rand -hex 32)" > .env)   # once
docker compose up -d
curl -s 'http://127.0.0.1:8095/search?q=test&format=json' | jq '.results | length'
```

A caller on another Docker stack joins the `searxng` network (`networks: { searxng: { external: true } }`)
and calls `http://searxng:8080`. A caller off the mini needs `SEARXNG_LISTEN` set to the mini's tailnet
address in `.env`, plus an ACL rule. Neither exists yet.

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
