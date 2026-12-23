## Notes on deploying a new version of the ReadingBat Server

Merge the version bump (version, image-tag pins, `CHANGELOG.md`, `RELEASE_NOTES.md`; see
"Releasing and deploying" in the README) to `master` and let CI pass on it. That includes
the `image-scan` job, which fails on a HIGH or CRITICAL vulnerability that has a fix; bump
the affected dependency or the base image digest to clear it. If the
`readingbat-core` version isn't on Maven Central, publish it to `~/.m2` from its tag first
(`make publish-local` in readingbat-core; see the README). To see what
still blocks a release, without pushing anything:

```bash
make release-check
```

Create and push a new docker image with:

```bash
make release
```

It reruns `release-check`, runs the full test suite from a clean build, asks before pushing,
then pushes `pambrose/readingbat:$VERSION` and `:latest` and checks them with
`make docker-verify`. If a run stops partway through the push or the check, finish with
`make docker-push` and `make docker-verify` directly: `release-check` refuses a version that
is already on Docker Hub. `docker-push` still checks the checkout (clean, on `master`, no
`SNAPSHOT`s) and readingbat-core's source before it pushes.

Then deploy it:

```bash
make deploy
```

It checks that `:latest` on Docker Hub is this checkout's version (`make docker-verify`), then
runs `railway redeploy --from-source` on the server's Railway service, which pulls `:latest`
again. It waits up to 10 minutes for that deployment to go live, and checks that the image it
runs is this version's. It needs the [`railway` CLI](https://docs.railway.com/cli), logged in
(`railway login`), and `jq`.

Railway sends visitors to the new deployment only once `/ping` answers. If the deployment fails,
so does `make deploy`, and the one that was running keeps serving. To go back to an earlier
release that did go live, choose **Rollback** on its deployment in Railway.

### Where it runs

The Railway project `readingbat` has two services:

| Service | What it is |
|---|---|
| `readingbat` | The server: `pambrose/readingbat:latest`, one replica in `us-west2` with 1 vCPU and 2 GB. Its health check is `/ping`, with 300 seconds to pass, and it restarts always, which the image's exit on an OOM needs |
| `Postgres` | PostgreSQL 18 with a volume, backed up daily and weekly. It has no public address |

- **The database.** `DBMS_URL` reaches Postgres over the project's private network:
  `jdbc:postgresql://${{Postgres.RAILWAY_PRIVATE_DOMAIN}}:5432/readingbat?sslmode=require`. The
  server signs in with a role of its own, not as `postgres`.
- **The port.** `PORT` is `8080`, the port each of the service's domains sends to.
- **Visitors' addresses.** `XFORWARDED_ENABLED` stays `true`. The server limits each visitor to
  10 requests a second, and without it would count everyone who arrives through Railway's edge
  as one visitor.
- **The domains.** `www.readingbat.com` and `readingbat.com` are CNAMEs to the names Railway gives
  for them, in Cloudflare, set to **DNS only**. Railway issues and renews their certificates, and
  needs the `_railway-verify` TXT records left in place.
- **The metrics.** Prometheus and Grafana are in a project of their own, `readingbat-prometheus`
  ([`docs/monitoring.md`](monitoring.md)).

### A release that adds a database migration

The server doesn't apply readingbat-core's migrations itself. When a release moves to a core version whose
`readingbat-core/src/main/resources/db/migration/` has new files, apply each of them by hand, in order,
before `make deploy`. The running server ignores a new table, but read a migration that changes or drops
something first: the server that is running still has to work after it.

Don't use readingbat-core's `make dbmigrate` on production. Flyway's history there lists only `V001`, with
the checksum of an older copy of the file, since the later migrations were applied by hand. Flyway stops at
that checksum, and its advice to run `repair` would only take it on to `V002`, which is already applied.

From a readingbat-core checkout at the new version's tag, open a `psql` shell on the database. Postgres
has no public address, so the CLI tunnels to it over SSH. That needs `psql` installed, and an SSH key of
this machine's registered with Railway, which `railway ssh keys add --key <public key file>` does once.
`railway list --json` shows the project's id.

```bash
railway connect Postgres --project <project id> --environment production
```

Then, for example for `V006`, which adds the table that evaluated content is stored in:

```
\connect readingbat
SELECT DISTINCT usename FROM pg_stat_activity WHERE datname = 'readingbat' AND pid <> pg_backend_pid();
SET ROLE <the role that the query shows>;
\i readingbat-core/src/main/resources/db/migration/V006__create_content_snapshots.sql
\dt content_snapshots
```

The query shows the role that the running server is signed in with. `SET ROLE` makes it the new table's
owner. The shell signs in as `postgres`, and a table that `postgres` owns is one the server can't read.
The last command should list the table with the server's role as its owner.

Without `V006`'s table the server still starts, but it logs `Unable to read the stored content` and builds
all of its content at every start.

### A release that changes the server's settings

Some releases need a setting changed along with the image, such as 3.6.0's `DBMS_URL`
(see `RELEASE_NOTES.md`), or 3.7.0's `AGENT_ENABLED=true`, which has to go: its readingbat-core
refuses to start while it is set. The new setting and the new image have to go live in one
deployment, since either may not start without the other. Push the image, set the variable
without deploying it, then run `make deploy`, which deploys both:

```bash
railway variable set KEY --stdin --skip-deploys \
  --project <project id> --environment production --service readingbat
make deploy
```

`--stdin` keeps the value out of the shell's history. A variable changed in Railway's dashboard is
only staged there, and `make deploy` doesn't pick it up. Pressing **Deploy** there starts a
deployment of its own.

The Prometheus agent starts only when `PROMETHEUS_PROXY` names the proxy, so removing it turns the
agent off. Step 4 of [`docs/monitoring.md`](monitoring.md) describes its settings.

Change `secrets/docker_env_vars` at the same time: `machines/content/run.sh` and
`docker-compose.yml` read their settings from a copy of it.
