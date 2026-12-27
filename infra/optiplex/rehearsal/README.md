# infra/optiplex/rehearsal: the release load gate's host on svc-1

Close Listening's release run has a load gate (Player's `scripts/load_gate/gate.py`): about 23 minutes against a
clone of prod's corpus database, for each release. It runs on `svc-1` (operator, 2026-12-23), not on `ci-1`: `ci-1`'s
own CI load was above 16 in 1.6% of minutes and peaked at 58.7 in a week, and the gate gives NOT RUN above 16.

The gate picks its engine by a named docker context and reaches its api on the host's `127.0.0.1`, so the job runs
natively on the host, not in a runner container like the CI runners (`infra/x3/ci-runner`).

| Piece | What |
|---|---|
| user `rehearsal` | no sudo, not in the docker group; its slice is capped at CPUs 0-11 (the P-cores) and 24 GB, so the gate's load stays under its guard and `svc-1`'s services keep the E-cores |
| `rehearsal-docker.service` | its rootless engine, docker context `svc1-rehearsal`; published ports reach the host's loopback (rootlesskit's port driver) |
| `rehearsal-runner.service` | the Actions runner 2.338.2, native, registered to `chipi/closelistening-integration` only as `svc-1-rehearsal`, labels `self-hosted, svc1-rehearsal`, one job at a time |
| `docker-compose.postgres.yml` | the corpus Postgres as prod's (chipi/infra's image digest, settings and limits, and its `roles.sql`): container `rhx-postgres-postgres-1` on network `rhx-db`, alias `postgres` |
| volume `rhx-corpus`, `/srv/rehearsal/assets`, `/srv/rehearsal/search-index` | the corpus files, the assets and the search index the gate mounts |
| `/srv/rehearsal/secrets/` (mode 700) | `pg.env`, the role passwords generated at setup; `podcast_database_corpus_ro_url` for `--corpus-ro-url-file`; `podcast_database_migrator_url` for a schema upgrade of the clone (a tool reads it by path) |

**The data comes from infra's refresh** (chipi/infra, written by infra): a dump of the database rhx serves the gate,
`rhx_clone_rebuild4`, restored here, then the volume, the assets and the index, each time rhx gets a new rebuild.
After a restore it re-applies the `corpus_ro` grants. It is a clone, so a new refresh is the recovery; it is not in
`svc-1`'s nightly backup.

The job passes `--docker-context svc1-rehearsal --corpus-ro-url-file /srv/rehearsal/secrets/podcast_database_corpus_ro_url
--assets-dir /srv/rehearsal/assets --search-index-dir /srv/rehearsal/search-index`; the container, network and
volume names are the gate's defaults.

## Install

`sudo bash /srv/deploy/agentic-ai-homelab/infra/optiplex/rehearsal/setup.sh <roles.sql> [<token-file>]`, ending
`SETUP PASS`. `<roles.sql>` is chipi/infra's `infra/postgres/roles.sql` (private, so the agent pipes it in; done
2026-12-23 at chipi/infra 6ba1853). `<token-file>` holds a registration token:
`gh api -X POST repos/chipi/closelistening-integration/actions/runners/registration-token -q .token`. The script's
header has the undo.

As the operator's account on `svc-1`:
`sudo -u rehearsal env HOME=/var/lib/rehearsal XDG_RUNTIME_DIR=/run/user/$(id -u rehearsal) docker --context svc1-rehearsal ps`.

## Not covered

- The refresh (infra's), and the Integration job that calls the gate.
- When `roles.sql` changes on prod, run the setup again with the new file.
- The runner's work folder and the gate's images live in `rehearsal`'s home; nothing prunes them yet.
- No alert on this runner going offline; the release run waits for it instead.
