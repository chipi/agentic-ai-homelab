# Umami — self-hosted web analytics

Single, self-hosted analytics tool for orrery (and later podcast), running on svc-1 since
2026-12-23 (see "On svc-1" below), before that on the `homelab` Mac mini. Decision + rationale:
[ADR-0007](../../docs/adr/ADR-0007-umami-self-host-analytics.md). Tracking issue: #8.

## Stack

- `umami` — the Node app (`ghcr.io/umami-software/umami:postgresql-latest`).
- `umami-db` — a dedicated `postgres:16-alpine` (not shared with GlitchTip/Langfuse).
- Published on **`:3001`** (Grafana holds `:3000`).

## Run

```sh
cp .env.example .env      # fill secrets (see below)
docker compose up -d
curl -fsS http://localhost:3001/api/heartbeat   # 200 = up
```

Secrets:
```sh
UMAMI_DB_PASSWORD=$(openssl rand -hex 24)
UMAMI_APP_SECRET=$(openssl rand -hex 32)
```

First run creates a default admin **`umami` / `umami`** — **rotate immediately**
(Settings → Profile → Password).

## The public-ingress split (important)

Unlike the rest of the mini (tailnet-only), Umami's **tracking beacon must be
public** — visitor browsers load `script.js` and POST events from the open
internet. So:

- **Admin UI** — **tailnet-only**. The operator reaches it over HTTPS at
  **`https://umami.tail6d0ed4.ts.net`** (via Tailscale certificate node/Caddy reverse-proxy).
  It needs its own node ∵ Umami is a Next.js app that emits root-absolute `/_next` assets 
  which 404 under a stripped `/umami` subpath. The container binds loopback `:3001` 
  internally (`UMAMI_LISTEN`); the web UI is served via the dedicated `umami` node.
- **Beacon path** — exposed publicly via **Tailscale Funnel** or **Cloudflare
  Tunnel** (operator decision, #8). Only the collection endpoint is public.

## Wire up a site (e.g. orrery)

1. Log into the admin UI → **Settings → Websites → Add** → name + domain.
2. Copy the tracking snippet; the `data-website-id` is the site's UUID.
3. Point `src` at the **public** beacon host (the tunnel/Funnel URL), not the
   tailnet address:
   ```html
   <script defer src="https://<public-umami-host>/script.js"
           data-website-id="<uuid>"></script>
   ```
4. For orrery: replace the current (hosted-Umami) snippet with this one.

## Ops

- Data lives in the `umami-db-data` volume (Postgres). Back it up with the mini's
  usual volume backup.
- Upgrades: bump the image (pinned by digest in `docker-compose.yml`), then
  `docker compose pull && up -d`. Umami self-migrates.
- **Before any upgrade, tell the Orrery session.** Orrery pins the tracker with SRI
  (`integrity="sha384-…"` on `https://analytics.orrerylearn.com/script.js`, constant
  `UMAMI_SCRIPT_INTEGRITY` in orrery's `src/lib/analytics.ts`). If the new image changes
  `script.js`, browsers refuse it and orrery's analytics stop with no error anywhere else. Bump
  the hash in the same window. Check the served hash with
  `curl -s https://analytics.orrerylearn.com/script.js | openssl dgst -sha384 -binary | openssl base64 -A`
  (3.3.1: `FeSgFWhRpNmUWqmtRLZpDSRTuxgovbVqlyM0OaJpq2IanhF2u3xjYziXsyXR9Kg/`, checked
  2026-10-17). Orrery's `validate-prod` also fails on a mismatch.

## Related

- Systems index: [`infra/README.md`](../README.md)
- Global docs: [Pillar 2 — Local AI infra](https://github.com/chipi/agentic-ai-homelab/blob/main/docs/local-ai-infra.md)

## On svc-1

Since 2026-12-23 (23:05Z) this stack runs on svc-1 (`100.108.94.75`), not the mini
([ADR-0016](../../docs/adr/ADR-0016-svc-1-services-off-the-mini.md) wave 2). The `:3001` and mini text above is the
earlier state.

- `umami` on `18062`; `umami-db` on `18063`, for the mini's Grafana Umami datasource (url `100.108.94.75:18063`).
  The network `umami_default` is `10.230.3.0/24`. The mini's Caddy proxies `umami.tail6d0ed4.ts.net` to `18062`.
- Start: `docker compose -f docker-compose.yml -f docker-compose.svc-1.yml up -d` in this folder on svc-1.
- The mini's `127.0.0.1:3001` is a forward to it ([`infra/svc1-forward`](../svc1-forward/README.md)).
- Rollback: the mini's copy is stopped with its volumes intact until 2026-12-30.
