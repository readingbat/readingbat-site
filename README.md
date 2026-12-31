# ReadingBat Site

[![CI](https://github.com/readingbat/readingbat-site/actions/workflows/ci.yml/badge.svg)](https://github.com/readingbat/readingbat-site/actions/workflows/ci.yml)
[![Kotlin](https://img.shields.io/badge/language-Kotlin-7F52FF.svg?logo=kotlin&logoColor=white)](https://kotlinlang.org/)
[![JDK](https://img.shields.io/badge/JDK-25-007396.svg?logo=openjdk&logoColor=white)](https://adoptium.net/)
[![Ktor](https://img.shields.io/badge/Ktor-3.6-087CFA.svg?logo=ktor&logoColor=white)](https://ktor.io/)
[![Gradle](https://img.shields.io/badge/Gradle-9.9-02303A.svg?logo=gradle&logoColor=white)](https://gradle.org/)
[![License](https://img.shields.io/github/license/readingbat/readingbat-site.svg)](LICENSE.txt)
[![GitHub release](https://img.shields.io/github/v/release/readingbat/readingbat-site.svg?logo=github)](https://github.com/readingbat/readingbat-site/releases)
[![Docker Pulls](https://img.shields.io/docker/pulls/pambrose/readingbat.svg?logo=docker&logoColor=white)](https://hub.docker.com/r/pambrose/readingbat)
[![Docker Image Size](https://img.shields.io/docker/image-size/pambrose/readingbat/latest.svg?logo=docker&logoColor=white)](https://hub.docker.com/r/pambrose/readingbat)
[![Last commit](https://img.shields.io/github/last-commit/readingbat/readingbat-site.svg?logo=github)](https://github.com/readingbat/readingbat-site/commits/master)

The deployable content host for [readingbat.com](https://readingbat.com). This
repo is intentionally thin: the web server, routing, persistence, and challenge
runtime all live in [`readingbat-core`](https://github.com/readingbat/readingbat-core),
which is consumed here as a binary dependency. What lives in this repo is the
*content composition* and the deployment plumbing around it.

## Site Content

- [Top-level `Content.kt`](src/main/kotlin/Content.kt) — composes the full site
- [Java and Kotlin content](https://github.com/readingbat/readingbat-java-content/blob/master/src/main/kotlin/Content.kt)
- [Python content](https://github.com/readingbat/readingbat-python-content/blob/master/src/Content.kt)

## Code Content Repos

- [Java and Kotlin](https://github.com/readingbat/readingbat-java-content)
- [Python](https://github.com/readingbat/readingbat-python-content)

## Requirements

- JDK 25 (the Gradle toolchain will resolve one via [foojay](https://foojay.io/) if you don't already have it)
- Docker + `buildx` (only needed for releases)

All other versions — Gradle, Kotlin, Ktor, plugins — are pinned in
[`gradle/libs.versions.toml`](gradle/libs.versions.toml).

## Build and run

```bash
./gradlew run                # run the app locally
./gradlew build -x test      # build without tests
./gradlew buildFatJar        # produce build/libs/server.jar
java -jar build/libs/server.jar
```

The app listens on `8080` (HTTP) by default, with additional ports for JMX and
metrics — see the [`Dockerfile`](Dockerfile) for the full list.

## Test

```bash
export GITHUB_OAUTH=$(gh auth token)
./gradlew check              # full verification (tests + lint)
./gradlew test               # tests only
```

The tests load every challenge from the content repos on GitHub, so they need a token in `GITHUB_OAUTH`.
Any token that can read public repos will do. `make tests` and `make release` run them too, with `gh`'s token
when `GITHUB_OAUTH` isn't set.

Tests use [Kotest](https://kotest.io) `StringSpec`. Test sources live under
`src/test/kotlin/com/readingbat/`.

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on every push and pull
request against `master`. It builds, tests, and lints on JDK 25 (Temurin) with a
single `./gradlew build` — `detekt` and `lintKotlin` both attach to `check`, so
that one command is the same verification you get locally. Its actions are pinned
to commit SHAs, which Dependabot bumps weekly.

[`.github/workflows/security.yml`](.github/workflows/security.yml) builds the image
and scans it with [Trivy](https://trivy.dev) on the same events and weekly, because a
newly published CVE can affect code that hasn't changed. It fails on a HIGH or CRITICAL
vulnerability that has a fix, and `make release-check` requires it to have passed.

## Lint and format

```bash
./gradlew lintKotlin detekt  # static analysis + style check
./gradlew formatKotlin       # apply ktlint fixes
```

Project formatting rules are in [`.editorconfig`](.editorconfig). Line endings are
normalized by [`.gitattributes`](.gitattributes): text files are stored and checked
out with LF (`*.bat` is the sole CRLF exception), so `gradlew` and the `machines/`
shell scripts stay runnable on Linux and in Docker regardless of your
`core.autocrlf` setting.

## Makefile shortcuts

Most common workflows have a `make` target. Run `make help` for the full list:

```bash
make build                   # build (no tests)
make tests                   # full test suite (always reruns the tests)
make lint                    # lintKotlin + detekt
make format                  # apply formatting
make uberjar                 # build the fat jar
make run-uber                # run the fat jar
make docker-build            # build the image for this machine into local Docker (readingbat:local)
make docker-scan             # docker-build, then list the image's CVEs with Docker Scout
make release-check           # check the checkout is fit to release (pushes nothing)
make release                 # gate + test, then push and verify the multi-arch image
make deploy                  # deploy :latest to Railway, pulling it again (railway, jq; checks it is VERSION)
make logs                    # follow the Railway service's runtime log (railway, jq)
make served-versions         # list the version each Railway service is running (railway, jq)
make upgrade-wrapper         # bump the Gradle wrapper to the catalog-pinned version
make monitoring-up           # run the Railway monitoring stack locally (make proxy-cert first)
```

## Docker

The image is built from `eclipse-temurin:25-jdk-alpine`, pinned by digest (Dependabot
proposes digest bumps), runs as a non-root `readingbat` user that can write only to
`/app/dumps`, and declares a `HEALTHCHECK` on `/ping` (on `$PORT` when set). `make release`
publishes a multi-arch (`linux/amd64,linux/arm64`) image to
`pambrose/readingbat:{latest,$VERSION}`. To check an image before releasing it,
`make docker-scan` builds one locally (`readingbat:local`, never pushed) and lists its
CVEs with Docker Scout. That includes the libraries inside `server.jar`, which a scan of the
base image can't see. CI also scans the built image, with Trivy, so the two can report
different results (see [Continuous integration](#continuous-integration)).

The Prometheus JMX exporter agent is vendored in `jmx/` and named in the Dockerfile's
`ENTRYPOINT`. `make versions` does not see it, so check the
[jmx_exporter releases](https://github.com/prometheus/jmx_exporter/releases) when refreshing
dependencies.

A multi-instance local composition is provided in
[`docker-compose.yml`](docker-compose.yml).

The image sets `JAVA_TOOL_OPTIONS` to write a heap dump on `OutOfMemoryError`, into
`/app/dumps`, and then to exit, so the restart policy replaces a JVM that may have lost a
thread to the OOM rather than leaving it serving traffic. Each composed service gets its own
**named volume** at `/app/dumps`. Two reasons it is a named volume rather than a bind mount:
Docker creates a missing bind-mount directory as `root` while the container runs as uid 1000,
so the JVM could not write the dump, whereas a named volume is initialized from the image's
own `/app/dumps` and inherits its `readingbat` ownership. And one volume per service, because
each container is pid 1 in its own namespace, so every dump is named `java_pid1.hprof`, and
the JVM will not overwrite an existing one — on a shared volume only the first OOM in any of
the three would leave a dump.

Retrieve a dump with the command below. It moves the file off the volume rather than copying
it; a `java_pid1.hprof` left behind means the next OOM writes no dump at all.

```bash
docker run --rm -v readingbat-site_readingbat0-dumps:/dumps -v "$PWD":/out \
  alpine mv /dumps/java_pid1.hprof /out/
```

Two things to know. A dump is roughly the size of the live heap, and `MaxRAMPercentage=60`
allows that to be most of the machine's RAM — keep an eye on disk. And a dump is a copy of
live memory: it contains session secrets, database credentials and user data, so treat the
file itself as a secret. Setting `JAVA_TOOL_OPTIONS` in `docker_env_vars` overrides the image
default, since `env_file` wins over `ENV`.

## Releasing and deploying

1. Bump `version=` in `gradle.properties`.
2. Bump the pinned image tags in [`docker-compose.yml`](docker-compose.yml) and
   `machines/content/run.sh` to the new version.
3. Move `[Unreleased]` entries in [`CHANGELOG.md`](CHANGELOG.md) under the new
   version and add a highlights entry to [`RELEASE_NOTES.md`](RELEASE_NOTES.md).
4. Merge to `master` and let CI pass, including the Trivy image scan. `make release-check`
   lists anything still missing from steps 1–3.
5. `make release` to test, then push and verify the Docker image (it asks first).
6. `make deploy` to deploy it on [Railway](https://railway.com) (needs `jq`, and the `railway`
   CLI logged in). If the release changes a setting, set it on the service first; the runbook
   in [`docs/release_notes.md`](docs/release_notes.md) explains how.
7. Cut a GitHub release: tag `X.Y.Z` (no `v` prefix), title `vX.Y.Z`.

### A `readingbat-core` that isn't on Maven Central

The site can depend on a `readingbat-core` version that was never published to
Maven Central, as long as it is a tag in `readingbat-core`:

1. In `readingbat-core`, check out the tag and run `make publish-local`, which
   puts the version in `~/.m2`. Gradle looks there for `com.readingbat`
   artifacts after Maven Central.
2. Point `readingbat` in `gradle/libs.versions.toml` at that version.

CI finds the version missing from Central, builds it from its tag, and tests
the site against that build. `make release-check` refuses a version that is
neither on Central nor tagged, or that is missing from `~/.m2`. The image is
built from your `~/.m2` copy, so publish it from the tag itself.

## Monitoring

The server embeds a [prometheus-proxy](https://github.com/pambrose/prometheus-proxy) agent,
which dials a proxy in a Railway project of its own. Prometheus scrapes the server's
metrics through it, and Grafana shows them, behind one login-protected domain, and sends
alerts to Slack. Everything Railway builds is in [`monitoring/`](monitoring), one folder per
service; [`docs/monitoring.md`](docs/monitoring.md) covers how the pieces connect, the
setup, rotating the secrets, and what to check when the dashboards go blank.

## Project conventions

See [`CLAUDE.md`](CLAUDE.md) for repo conventions (version-catalog discipline,
configuration-cache safety, `shadowJar` duplicate handling, and the gotchas that
the code alone won't teach you) — useful for both humans and AI coding agents.

## License

Apache License 2.0 — see [`LICENSE.txt`](LICENSE.txt).
