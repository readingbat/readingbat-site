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

To see what is running now, the monitoring services included:

```bash
make railway-versions
```

The server runs `:latest`, so its version is the one on Docker Hub with the digest Railway recorded. The
monitoring services' versions are read from the commit Railway built each from, so run `git fetch` if one
shows as `unknown`.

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
`readingbat-core/src/main/resources/db/migration/` has new files, apply them with that version's
`make dbmigrate`, before `make deploy`. The running server ignores a new table, but read a migration that
changes or drops something first: the server that is running still has to work after it.

Postgres has no public address, so the CLI tunnels to it over SSH. That needs an SSH key of this machine's
registered with Railway, which `railway ssh keys add --key <public key file>` does once.
`railway list --json` shows the project's id. Open the tunnel, and leave it running:

```bash
railway connect Postgres --project <project id> --environment production --tunnel-only --port 5433
```

It prints the `postgres` login, which these steps don't use. In another terminal, in a readingbat-core
checkout at the new version's tag:

```bash
settings() {
  railway variable list --project <project id> --environment production --service readingbat --json
}
export DBMS_URL=jdbc:postgresql://localhost:5433/readingbat
export DBMS_USERNAME="$(settings | jq -r .DBMS_USERNAME)"
export DBMS_PASSWORD="$(settings | jq -r .DBMS_PASSWORD)"

make dbinfo       # only the new migrations should be Pending
make dbmigrate
make dbinfo       # nothing should be Pending
```

These are the server's own settings, apart from the address. They make the server's role the owner of a new
table; the server can't read one that `postgres` owns. If that checkout has a `secrets/secrets.env` with
`DBMS_` settings, take them out first, because they win over the shell's.

**Close both terminals afterwards.** Anything else run with those settings, such as `make run`, would use
production. `make dbclean`, which drops everything, refuses any port but 5432, so never open the tunnel on
that one.

Flyway's history starts at a baseline of `V005`, since the migrations before that were applied by hand. The
record from before it, of `V001` in 2020, is in `flyway_schema_history_2020`.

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
