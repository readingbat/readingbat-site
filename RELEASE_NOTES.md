# Release Notes

Per-version highlights for `readingbat-site`. For the complete change log, see
[`CHANGELOG.md`](CHANGELOG.md). For the *deployment runbook* (how to push a
release to Railway), see [`docs/release_notes.md`](docs/release_notes.md).

---

## v3.9.0 — 2026-12-31

A security release. `readingbat-core` 3.10.0 fixes a script injection in the
class summary page: a crafted link could run script in the account of the
teacher who opened it. A push that breaks a challenge also no longer takes it
off the site.

**Deploy it soon.** It is a drop-in bump from 3.8.0: no database migration and
no settings change, so push the image and run `make deploy`. The first start
evaluates every challenge again in the background, and serves the stored
content meanwhile.

- Bumped `readingbat-core` to 3.10.0. A challenge that a push breaks keeps its
  old source and answers until a push fixes it, while the rest of the push
  goes live. The system admin page names the challenges kept in an old
  version.
- "Clear answer history" deletes a student's answers, where it used to keep a
  blank one for each question. "# that started" on a teacher's group page
  counts only students who have given an answer.
- Deleting a class asks first even if its description has an apostrophe, and
  checking answers no longer hangs when the login has expired.
- One challenge that can't be evaluated no longer breaks the student and class
  summaries, and a teacher's pages no longer miss their last live update on a
  busy server.
- Security: github-api 1.332 fixes a high-severity advisory, and Jackson
  2.23.1 four medium ones.
- The monitoring stack runs Grafana 13.4.1.
- Bumped the pinned image tags in `docker-compose.yml` and
  `machines/content/run.sh` to 3.9.0.

## v3.8.0 — 2026-12-23

A content and hosting release. `readingbat-core` 3.9.0 keeps the evaluated
content in the database, so a restart serves it at once and a push to a
content repo reaches the site within minutes. It is also the first release
since readingbat.com moved from Digital Ocean to Railway.

**Upgrade step required.** Apply `readingbat-core` 3.9.0's `V006` migration to
the production database before `make deploy`, as the role the server signs in
with (`docs/release_notes.md`). Without its table the server still runs, but
evaluates every challenge again at each start. readingbat.com's production
database has had the migration since 2026-12-23.

- Bumped `readingbat-core` to 3.9.0. The server checks the content repos at
  startup and every 10 minutes, and evaluates only the challenges that
  changed. The first start on a new `readingbat-core` version evaluates them
  all once more, and serves the stored content meanwhile.
- The language and group pages load faster for someone who is signed in: one
  database query finds a page's check marks, in place of one per challenge.
- The system admin page has a "Check for New Content" button, and loses three
  that stored content leaves without a use, as `/admin` loses "Delete All
  Data".
- readingbat.com runs on Railway, with its dashboards at
  `https://screens.readingbat.com`. `make deploy` and `make logs` use the
  `railway` CLI in place of `doctl`.
- The image limits the heap to 60% of the container's memory, down from 75%,
  which leaves room for evaluating every challenge at once in 2 GB.
- `ContentTests` fails when a content repo can't be read, where it used to
  pass without checking any challenges. It needs a GitHub token, which
  `make tests` and `make release` take from `gh` when `GITHUB_OAUTH` isn't
  set.
- Bumped the pinned image tags in `docker-compose.yml` and
  `machines/content/run.sh` to 3.8.0.

## v3.7.0 — 2026-12-21

A monitoring and security release. `readingbat-core` 3.8.0 embeds the
Prometheus agent in the server, and `monitoring/` adds the Railway stack
that replaces the metrics machine and that the agent connects to.

**Upgrade step required.** Push the image, change the Digital Ocean app's
settings, then run `make deploy`. Set `PROMETHEUS_PROXY`,
`PROMETHEUS_AGENT_TOKEN` and `PROMETHEUS_PROXY_CERT`, which connect the agent
to the proxy on Railway (step 4 of `docs/monitoring.md`), and remove
`AGENT_ENABLED`, there and from `secrets/docker_env_vars`: readingbat-core
3.7.0 and later stop at startup while it is `true`. The deployment that
saving the settings starts reuses the 3.6.1 image, which runs fine with them;
`make deploy` pulls 3.7.0 (`docs/release_notes.md`). The metrics machine's
`agent_metrics` target shows as down from then on, since the agent no longer
connects there.

- Bumped `readingbat-core` to 3.8.0, by way of 3.6.2 and 3.7.0. The agent's
  settings move to `prometheus-proxy.agent` in `application.conf`, its admin
  server listens on 127.0.0.1 only, and the image no longer exposes 8083 or
  8093. 3.6.2 stops reading `RESEND_API_KEY` and `RESEND_SENDER_EMAIL`, which
  a deployment can drop.
- The Kotlin scripting runtime moves from 2.4.10 to 2.5.0, whose engine frees
  each script state again, so the heap stays flat; the Kotlin challenges
  evaluate somewhat slower.
- `monitoring/`: prometheus-proxy 4.11.0, Prometheus 3.17.0, Grafana 13.4.0
  with a ReadingBat dashboard and Slack alerts, and a Caddy front end, set up
  as `docs/monitoring.md` describes. Railway deploys each service from
  `master` once CI passes on a commit that touches its folder, and
  `make monitoring-up` runs the stack locally.
- Security: prometheus-proxy 4.11.0's Netty fixes two high-rated CVEs, and
  the Dockerfile's `apk upgrade` takes Alpine's patched OpenSSL 3.5.10 and
  busybox 1.37.0-r35 ahead of a Temurin rebuild. `security.yml` scans the
  built image with Trivy on every pull request, on `master`, and weekly, and
  `make release-check` requires that scan to pass.
- Bumped Kotlin to 2.5.0, Ktor to 3.6.3, Kotest to 6.3.0, kotlinter to 6.0.0,
  detekt to 2.0.0-alpha.8, and the Gradle wrapper to 9.9.4.
- Bumped the pinned image tags in `docker-compose.yml` and
  `machines/content/run.sh` to 3.7.0.

## v3.6.1 — 2026-11-03

A `readingbat-core` update to the Sessions admin page, and deploy tooling. A
drop-in bump from 3.6.0: no settings change, so push the image and run
`make deploy`.

- Bumped `readingbat-core` to 3.6.1. The Sessions page shows when each session
  logged in, in place of its last activity, and where it was, in one Location
  column. It no longer splits a session across rows when its IP or user agent
  changes, so each row carries the session's full request count, and it covers
  the last 7 days by default, up from 2.
- `make deploy` deploys with `doctl`, pulling `:latest` again, after checking
  that `:latest` on Docker Hub is this checkout's version. It fails if the
  deployment does.
- `make logs` follows the app's runtime log with `doctl`, replacing
  `make do-log`.
- The deploy runbook (`docs/release_notes.md`) now says to run `make deploy`
  after saving a setting in the app. The deployment that saving starts reuses
  the image the app already has, so on its own it never ships a new release.
- Bumped the pinned image tags in `docker-compose.yml` and
  `machines/content/run.sh` to 3.6.1.

## v3.6.0 — 2026-11-02

A security release. `readingbat-core` 3.6.0 replaces the pgjdbc-ng database
driver, whose final release bundles a Netty with a critical CVE and no fix
coming, with the PostgreSQL JDBC driver.

**Upgrade step required.** Change `DBMS_URL` in the Digital Ocean app and in
`secrets/docker_env_vars`, keeping the host, port, and database:

```
jdbc:pgsql://<host>:<port>/readingbat?ssl.mode=Require        # before
jdbc:postgresql://<host>:<port>/readingbat?sslmode=require    # after
```

3.6.0 stops at startup on the old form, and 3.5.x on the new one. Push the
image, save the new URL in the app, then run `make deploy`. The deployment that
saving the URL starts reuses the 3.5.x image, so it fails and is rolled back;
`make deploy` pulls 3.6.0 (`docs/release_notes.md`). Leave
`DBMS_DRIVER_CLASSNAME` unset.

- The image no longer ships pgjdbc-ng's Netty 4.1.63, which the server's TLS
  connection to the database ran through. Docker Scout's count for the image
  drops from 19 CVEs (one critical, seven high) to 4, none critical or high.
- Bumped the pinned image tags in `docker-compose.yml` and
  `machines/content/run.sh` to 3.6.0.

## v3.5.1 — 2026-11-02

A `readingbat-core` update that stops logging anonymous traffic, Docker image
hardening, a dependency refresh, and build cleanup.

- Bumped `readingbat-core` to 3.5.1, which records only logged-in users'
  requests. Crawlers and bots that keep the session cookie no longer fill
  `server_requests` and `browser_sessions`, anonymous visitors no longer cost
  an ipgeolocation.io lookup, and active-session counts (admin pages and
  Prometheus metrics) now cover logged-in sessions only. It also publishes a
  strict 2.4.10 pin on the Kotlin scripting runtime, so this project drops its
  own copy of that hold; the scripting jars resolve exactly as before.
- Bumped Ktor to 3.6.1, Kotest to 6.2.6, and the Gradle versions plugin to
  0.67.0; upgraded the Gradle wrapper to 9.8.2.
- The image now exits on an `OutOfMemoryError`, after writing the heap dump,
  so the restart policy replaces the damaged JVM; `machines/content/run.sh`
  gains `--restart=unless-stopped` (in place of `--rm`) to match. Retrieve a
  dump by *moving* it off the volume: the JVM never overwrites an existing
  `java_pid1.hprof`, so one left behind means the next OOM writes none.
- The runtime user can write only to `/app/dumps`; the jar, `Content.kt`, and
  config are root-owned and read-only to the server.
- The image upgrades `libexpat` and drops `binutils`, clearing the seven
  high-severity CVEs Docker Scout reports for the base image.
- The base image is pinned by digest, with Dependabot proposing weekly digest
  bumps; the vendored JMX exporter agent moves from 1.5.0 to 1.7.0; the
  `HEALTHCHECK` follows `$PORT`; unused ports 8091 and 8092 are no longer
  exposed.
- Build cleanup: dropped two unused dependencies, two unused `BuildConfig`
  fields (one of which forced a recompile every day), and a hand-written
  script-engine service file the fat jar already merges.
- CI pins its actions to commit SHAs, updated to their current releases, and
  Dependabot now keeps them current.
- `make docker-push` checks the checkout before it replaces `:latest`, and
  the release checks catch gitignored files that would otherwise ship in the
  image. New `make docker-build` and `make docker-scan` targets build the
  image locally and scan it with Docker Scout.
- The site can run on a `readingbat-core` release that is tagged but not on
  Maven Central. Publish it to `~/.m2` from the tag (`make publish-local` in
  readingbat-core). CI builds the same tag itself, and `make release-check`
  accepts the version instead of refusing `mavenLocal()`.

## v3.5.0 — 2026-10-12

A guarded release flow, heap dumps on OOM, and a dependency refresh.

- Bumped `readingbat-core` to 3.5.0.
- Held the Kotlin scripting jars that challenges run on at 2.4.10, while the
  project itself builds with Kotlin 2.4.21. From Kotlin 2.4.20 on, every
  JSR-223 script state keeps its compiler environment (about 27 MB) reachable,
  and `readingbat-core` 3.5.0 starts a new state for every Kotlin script it
  evaluates, so the newer jars would grow the heap with each Kotlin challenge.
- Bumped Kotlin to 2.4.21, the BuildConfig plugin to 6.1.2, and the Gradle
  versions plugin to 0.66.0; upgraded the Gradle wrapper to 9.8.1.
- The image now writes a heap dump to `/app/dumps` on `OutOfMemoryError`, and
  `docker-compose.yml` and `machines/content/run.sh` mount a named volume there
  so the dump outlives the container. A dump is a copy of live memory, secrets
  and user data included, so treat the file as a secret.
- `make release` now gates the push: it runs the new `make release-check`
  (which pushes nothing), the full test suite from a clean build, and a `[y/N]`
  confirmation, then checks the published image with the new
  `make docker-verify`. It no longer overwrites an image already on Docker Hub.
- `make versions` lists only what is out of date; `make versions-all` prints
  the plugin's full report.

## v3.4.0 — 2026-09-21

Dependency refresh and line-ending hygiene.

- Bumped `readingbat-core` to 3.4.0.
- Bumped Ktor to 3.6.0, Kotest to 6.2.5, detekt to 2.0.0-alpha.6, kotlinter to
  5.7.0, the BuildConfig plugin to 6.1.1, and the Gradle versions plugin to
  0.64.0; upgraded the Gradle wrapper to 9.7.1.
- Added `.gitattributes` so text files are stored and checked out with LF,
  keeping `gradlew` and `machines/**/*.sh` executable on Linux and in Docker no
  matter how a contributor has `core.autocrlf` set.
- Fixed the changelog compare links that pointed at tags which were never
  created.

## v3.3.3 — 2026-08-01

Dependency refresh and leaner agent guidance.

- Bumped `readingbat-core` to 3.3.1.
- Bumped the Gradle versions plugin to 0.57.0, which relocated its plugin ID
  from `com.github.ben-manes.versions` to `io.github.ben-manes.versions`.
- Trimmed `CLAUDE.md` of guidance derivable from the repo itself — the directory
  layout, the standard `./gradlew` invocations, and the CI/Dockerfile/editorconfig
  restatements — keeping the gotchas, design rationale, and non-standard
  conventions.

## v3.3.2 — 2026-07-26

CI automation and a dependency refresh.

- Added a GitHub Actions workflow that builds, tests, and lints every push and
  pull request on JDK 25 (Temurin).
- Bumped `readingbat-core` to 3.3.0, Kotlin to 2.4.10, Kotest to 6.2.3, and
  kotlinter to 5.6.0.
- Simplified the `shadowJar` signature-file excludes to a single vararg call.

## v3.3.1 — 2026-07-03

Dependency refresh and build-script cleanup.

- Bumped Ktor to 3.5.1, Kotest to 6.2.1, and detekt to 2.0.0-alpha.5; upgraded
  the Gradle wrapper to 9.6.1.
- Reorganized `build.gradle.kts` into focused `Project.configure*` helpers.
- Enabled Kotlin's unused-return-value checker on production code — kept off the
  test sources, where Kotest's fluent assertions would trigger false positives.

## v3.3.0 — 2026-06-15

Java 25 runtime, dependency refresh, and build hygiene.

- Upgraded the JVM toolchain and Docker base image to Java 25
  (`eclipse-temurin:25-jdk-alpine`).
- Bumped `readingbat-core` to 3.2.0, Kotest to 6.2.0, and detekt to
  2.0.0-alpha.4.
- Adopt `detekt` + `kotlinter` with a shared `.editorconfig` so editors and CI
  agree on formatting.
- Make the build safe under Gradle's configuration cache by switching the
  release-date field to a `ValueSource`.
- Centralize `gradle` and `jvm` versions in `libs.versions.toml`; modernize the
  `Makefile` with a self-documenting `help` target and portable fallbacks.
- Remove the legacy Heroku deploy descriptors (`Procfile`, `system.properties`);
  the app deploys via Docker on Digital Ocean Apps.
- Production logs now carry an ISO-8601 timestamp and thread name.

## v3.2.5 — 2026-05-04

Container hardening.

- Dockerfile now declares a `HEALTHCHECK` against `/ping` so orchestrators can
  detect a wedged container without an external probe.
- `COPY` instructions chown into the non-root runtime user so file ownership
  matches the user the JVM runs as.
- Bumped `readingbat-core` to 3.1.8.

## v3.2.4 — 2026-05-04

Routine `readingbat-core` refresh to 3.1.7.

## v3.2.3 — 2026-05-03

Build and Docker cleanups.

- Tightened the Docker build context to reduce image churn.
- Refactored `build.gradle.kts` and fixed broken content-repo URLs.
- Bumped `readingbat-core` to 3.1.6.

## v3.2.2 — 2026-04-25

Dependency refresh: `readingbat-core` 3.1.4, Ktor 3.4.3, Kotlin 2.3.21. Multi-arch
Docker platforms adjusted in the `Makefile`.

## v3.2.1 — 2026-04-12

Bumped `readingbat-core` to 3.1.3.

## v3.2.0 — 2026-04-04

Package migration.

- Code moved under the `com.readingbat` namespace.
- Gradle wrapper updated to 9.5.0; `versions` plugin to 0.54.0.
- Added a conditional `mavenLocal` repository for local development against
  unreleased `readingbat-core` builds.

## v3.1.5 — 2026-03-28

Bumped `readingbat-core` to 3.0.10.

## v3.1.4 — 2026-03-26

Switched the Docker base image to `eclipse-temurin:21-jdk-alpine` for a smaller
image footprint. Assorted dependency updates.

## v3.1.3 — 2026-03-21

`readingbat-core` 3.0.5 plus dead-code cleanup from review.

## v3.1.2 — 2026-03-19

Java 21 runtime.

- Upgraded the JVM toolchain and base image to Java 21.
- Modernized the Dockerfile.
- Upgraded the JMX Prometheus Java agent from 0.14.0 to 1.5.0.

## v3.1.1 — 2026-03-18

Routine dependency and config refresh.

## v3.1.0 — 2026-03-13

- Added a `deploy` Makefile target.
- Upgraded `readingbat-core` to 3.0.1.

## v3.0.0 — 2026-03-12

Major bump alongside `readingbat-core` 3.0.0; Gradle 9.4.0.

---

For older releases (2.x and 1.x), see [`CHANGELOG.md`](CHANGELOG.md).
