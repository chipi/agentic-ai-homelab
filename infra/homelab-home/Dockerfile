# The hub's jobs (src/scheduler.js runs status-job.js, ci-job.js and briefing-job.js on their schedule). docker-cli
# for hub-sources.js's two reads through `docker exec` (LiteLLM's and umami's databases, read-only, no password
# leaves the container). The code is bind-mounted from the checkout, not copied, so a pull is a restart, not a build.
FROM node:22-alpine
RUN apk add --no-cache docker-cli
WORKDIR /srv/deploy/agentic-ai-homelab/infra/homelab-home
CMD ["node", "src/scheduler.js"]
