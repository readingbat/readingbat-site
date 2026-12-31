.PHONY: default help clean clean-all build tests uberjar run-uber cc run versions versions-all lint detekt \
		detekt-baseline format docker-build docker-scan docker-push docker-verify release release-check \
		_check-checkout _check-core _confirm-release deploy logs railway-versions upgrade-wrapper proxy-cert \
		monitoring-up monitoring-down proxy-image _require-version _require-final-version _require-gradle-version

VERSION := $(shell sed -n 's/^version=\(.*\)/\1/p' gradle.properties)
GRADLE_VERSION := $(shell sed -n 's/^gradle-wrapper = "\(.*\)"/\1/p' gradle/libs.versions.toml)

PLATFORMS := linux/amd64,linux/arm64
IMAGE_NAME := pambrose/readingbat
DOCKER_HUB_TAGS_URL := https://hub.docker.com/v2/repositories/$(IMAGE_NAME)/tags
REPO_URL := https://github.com/readingbat/readingbat-site

# `make release` pushes only from a clean, up-to-date checkout of this branch whose GitHub CI has passed.
RELEASE_BRANCH ?= master
# The GitHub Actions jobs that must have passed for HEAD: build in ci.yml, image-scan in security.yml. Any other check
# run must not have failed either.
REQUIRED_CHECKS := build image-scan
# The files that pin $(IMAGE_NAME) to a tag. release-check fails unless every pin in each one is VERSION;
# keep this list in step with the "Versioning and releases" section of CLAUDE.md.
RELEASE_VERSION_FILES := docker-compose.yml machines/content/run.sh
# The paths whose files go into the image: the Dockerfile copies Content.kt, src/main/resources, and jmx/, and server.jar
# is built from src/main. `git status --porcelain` hides gitignored files, so _check-checkout looks for those here.
PACKAGED_PATHS := src/main jmx
# The image docker-build loads into the local Docker for docker-scan. It isn't an $(IMAGE_NAME) tag, so a stray
# `docker push` can't send it to Docker Hub.
LOCAL_IMAGE := readingbat:local
# The commit `make release` started from; _confirm-release refuses to push if HEAD has moved since.
HEAD_SHA := $(shell git rev-parse HEAD 2>/dev/null)
# The catalog's readingbat-core version, which _check-core requires to be on Maven Central or a readingbat-core tag.
CORE_VERSION := $(shell sed -n 's/^readingbat = "\(.*\)"/\1/p' gradle/libs.versions.toml)
CORE_REPO_URL := https://github.com/readingbat/readingbat-core
MAVEN_CENTRAL_URL := https://repo1.maven.org/maven2/com/readingbat
LOCAL_MAVEN_REPO ?= $(HOME)/.m2/repository
# The Railway project, and the service in it, that run $(IMAGE_NAME):latest. deploy and logs look the project up by name
# with the railway CLI, which must be installed and logged in (railway login), and read its JSON with jq.
RAILWAY_PROJECT := readingbat
RAILWAY_SERVICE := readingbat
RAILWAY_ENVIRONMENT := production
# The project that runs the monitoring stack, which railway-versions reports on too.
RAILWAY_MONITORING_PROJECT := readingbat-prometheus
# How often deploy looks at the deployment it started, and how many times: 10 minutes in all. The server is ready about 2
# minutes after it starts, and Railway gives its health check 5.
DEPLOY_POLL_SECS := 5
DEPLOY_TRIES := 120
# The monitoring stack Railway runs (monitoring/, docs/monitoring.md). make proxy-cert writes the proxy's certificate,
# its key and the agents' token here, which is gitignored; monitoring-up runs the stack locally with them.
PROXY_SECRETS_DIR := secrets/prometheus-proxy
MONITORING_COMPOSE := docker compose -f monitoring/docker-compose.yml
PROXY_IMAGE := pambrose/prometheus-proxy
PROXY_DASHBOARDS := monitoring/grafana/dashboards
# Shell for the start of a recipe line: sets $$target to the options that name the service, or fails. A project's ID is
# hex digits and dashes, so no project, or two of one name, is an error too.
RAILWAY_TARGET = id=$$(railway list --json | jq -r '.[] | select(.name == "$(RAILWAY_PROJECT)") | .id'); \
	case "$$id" in ''|*[!0-9a-f-]*) echo "ERROR: found no single Railway project named $(RAILWAY_PROJECT); is railway" \
		"installed and logged in (railway login), and jq installed?" >&2; exit 1;; esac; \
	target="--project $$id --environment $(RAILWAY_ENVIRONMENT) --service $(RAILWAY_SERVICE)"

default: help

help:  ## Show this help (list of targets)
	@awk 'BEGIN {FS = ":.*?## "; printf "Usage: make <target>\n\nTargets:\n"} \
		/^[a-zA-Z0-9_-]+:.*?## / {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

clean: ## Remove Gradle build outputs
	./gradlew clean

# Doesn't run Gradle, so it still works when the build script is broken.
clean-all: ## Remove Gradle build outputs and caches
	rm -rf build .gradle .kotlin

build: ## Build (skipping tests)
	./gradlew build -x test

lint: ## Run Kotlinter and detekt
	./gradlew lintKotlin detekt

format: ## Apply kotlinter formatting fixes
	./gradlew formatKotlin

detekt: ## Run detekt static analysis
	./gradlew detekt

detekt-baseline: ## Generate detekt baseline file
	./gradlew detektBaseline

# `test --rerun` runs the tests even when Gradle has an up-to-date or cached result for them. Everything else, such as
# compiling and lint, may come from the build cache.
tests: ## Run the full test suite, with gh's GitHub token unless GITHUB_OAUTH is set
	@export GITHUB_OAUTH="$${GITHUB_OAUTH:-$$(gh auth token)}"; \
	[ -n "$$GITHUB_OAUTH" ] || { echo "ERROR: the tests load the challenges from GitHub, so they need a token: log in" \
		"with gh auth login, or set GITHUB_OAUTH" >&2; exit 1; }; \
	echo "./gradlew check test --rerun"; \
	./gradlew check test --rerun

uberjar: ## Build the fat/uber JAR
	./gradlew buildFatJar

run-uber: uberjar ## Run the built uber JAR
	java -jar build/libs/server.jar

cc: ## Continuous compile (classes)
	./gradlew classes --continuous

run: ## Run the app via Gradle
	./gradlew run

# dependencyUpdates is marked incompatible with the configuration cache (build.gradle.kts), so a run with the cache on
# builds an entry only to discard it, and says so. --no-configuration-cache skips the cache for this run instead.
# build.gradle.kts gives the task a formatter that lists only what is behind; versions-all names the plugin's own plain
# report, which also lists everything up to date.
versions: ## List the dependencies with newer versions, and any that could not be checked
	./gradlew dependencyUpdates --no-configuration-cache --no-parallel

versions-all: ## The plugin's full dependency report, up-to-date dependencies included
	./gradlew dependencyUpdates --no-configuration-cache --no-parallel --output-formatter=plain

# --load puts the image into the local Docker; a docker-container builder, like the one docker-push selects, otherwise
# keeps the result to itself. It builds for this machine's platform only.
docker-build: uberjar ## Build the image for this machine's platform into the local Docker, as readingbat:local
	docker buildx build --load -t $(LOCAL_IMAGE) .

# Scans the image, not just its base: the libraries inside server.jar are only visible here.
docker-scan: docker-build ## Build the image locally, then list its CVEs with Docker Scout
	docker scout cves $(LOCAL_IMAGE)

# Runs release-check's checks on what goes into the image, but not its Docker Hub check, so it can finish a release
# that stopped partway through the push.
docker-push: _require-final-version _check-checkout _check-core uberjar ## Build and push the multi-arch image (VERSION and latest)
	# prepare multiarch
	docker buildx use readingbat-builder 2>/dev/null || docker buildx create --use --name=readingbat-builder
	docker buildx build --platform $(PLATFORMS) --push -t $(IMAGE_NAME):latest -t $(IMAGE_NAME):$(VERSION) .

docker-verify: _require-version ## Check the published VERSION image has every platform in PLATFORMS, and latest matches
	@out=$$(docker buildx imagetools inspect $(IMAGE_NAME):$(VERSION)) || exit 1; \
	for platform in $$(echo $(PLATFORMS) | tr ',' ' '); do \
		echo "$$out" | grep -q "Platform: *$$platform" \
			|| { echo "ERROR: $(IMAGE_NAME):$(VERSION) is missing $$platform" >&2; exit 1; }; \
	done; \
	latest=$$(docker buildx imagetools inspect $(IMAGE_NAME):latest | grep -m1 '^Digest:'); \
	[ -n "$$latest" ] && [ "$$latest" = "$$(echo "$$out" | grep -m1 '^Digest:')" ] \
		|| { echo "ERROR: $(IMAGE_NAME):latest is not $(IMAGE_NAME):$(VERSION)" >&2; exit 1; }; \
	echo "$(IMAGE_NAME):$(VERSION) (and :latest) published for $(PLATFORMS)"

# Pushes nothing: it fails unless this checkout is fit to release VERSION. The local checks run first, then the
# network ones (origin, GitHub's CI checks for HEAD, Docker Hub, readingbat-core's source). A network check that gets
# no clear answer fails.
release-check: _require-final-version _check-checkout ## Fail unless this checkout is fit to release VERSION
	@grep -q '^## \[$(VERSION)\]' CHANGELOG.md \
		|| { echo "ERROR: CHANGELOG.md has no [$(VERSION)] section" >&2; exit 1; }
	@grep -qE '^## v$(VERSION)( |$$)' RELEASE_NOTES.md \
		|| { echo "ERROR: RELEASE_NOTES.md has no v$(VERSION) section" >&2; exit 1; }
	@for f in $(RELEASE_VERSION_FILES); do \
		pins=$$(grep -oE '$(IMAGE_NAME):[^" ]+' "$$f"); \
		[ -n "$$pins" ] || { echo "ERROR: $$f pins no $(IMAGE_NAME) tag; update RELEASE_VERSION_FILES" >&2; exit 1; }; \
		stale=$$(echo "$$pins" | grep -vxF '$(IMAGE_NAME):$(VERSION)' | sort -u | sed 's/^/  /'); \
		[ -z "$$stale" ] || { printf 'ERROR: %s is not bumped to $(VERSION); it still pins:\n%s\n' \
			"$$f" "$$stale" >&2; exit 1; }; \
	done
	@docker info >/dev/null 2>&1 \
		|| { echo "ERROR: Docker isn't running; docker-push needs it" >&2; exit 1; }
	@git fetch -q --tags origin $(RELEASE_BRANCH) \
		|| { echo "ERROR: could not fetch $(RELEASE_BRANCH) and tags from origin" >&2; exit 1; }
	@[ "$$(git rev-parse HEAD)" = "$$(git rev-parse origin/$(RELEASE_BRANCH))" ] \
		|| { echo "ERROR: HEAD is not origin/$(RELEASE_BRANCH); pull or push first" >&2; exit 1; }
	@tagged=$$(git rev-parse -q --verify "refs/tags/$(VERSION)^{commit}"); \
	[ -z "$$tagged" ] || [ "$$tagged" = "$$(git rev-parse HEAD)" ] \
		|| { echo "ERROR: tag $(VERSION) points at another commit" >&2; exit 1; }
	@runs=$$(gh api "repos/{owner}/{repo}/commits/$$(git rev-parse HEAD)/check-runs" --paginate \
		--jq '.check_runs[] | "\(.status) \(.conclusion) \(.name)"') \
		|| { echo "ERROR: could not read HEAD's CI checks from GitHub; is gh logged in?" >&2; exit 1; }; \
	for name in $(REQUIRED_CHECKS); do \
		echo "$$runs" | grep -qx "completed success $$name" \
			|| { echo "ERROR: CI check '$$name' has not passed for HEAD" >&2; exit 1; }; \
	done; \
	failed=$$(echo "$$runs" | grep -Ev '^completed (success|skipped|neutral) ' | sed 's/^/  /'); \
	[ -z "$$failed" ] || { printf 'ERROR: CI has not passed for HEAD:\n%s\n' "$$failed" >&2; exit 1; }
	@code=$$(curl -s -o /dev/null -w '%{http_code}' "$(DOCKER_HUB_TAGS_URL)/$(VERSION)"); \
	case "$$code" in \
		404) ;; \
		200) echo "ERROR: $(IMAGE_NAME):$(VERSION) is already on Docker Hub; bump the version" >&2; exit 1;; \
		*) echo "ERROR: could not tell whether $(IMAGE_NAME):$(VERSION) is on Docker Hub (HTTP $$code)" >&2; exit 1;; \
	esac
	@$(MAKE) --no-print-directory _check-core
	@echo "Ready to release $(VERSION) from $$(git rev-parse --short HEAD)"

# What goes into the image must be committed, on RELEASE_BRANCH, and built from released versions. Offline; shared by
# release-check and docker-push.
_check-checkout:
	@test -z "$$(git status --porcelain)" \
		|| { echo "ERROR: the working tree is dirty; commit or stash first" >&2; exit 1; }
	@ignored=$$(git status --porcelain --ignored -- $(PACKAGED_PATHS) | sed -n 's/^!! /  /p'); [ -z "$$ignored" ] \
		|| { printf 'ERROR: these gitignored files would go into the image; delete or move them:\n%s\n' \
			"$$ignored" >&2; exit 1; }
	@branch=$$(git rev-parse --abbrev-ref HEAD); [ "$$branch" = "$(RELEASE_BRANCH)" ] \
		|| { echo "ERROR: releases are cut from $(RELEASE_BRANCH), not $$branch" >&2; exit 1; }
	@snapshots=$$(grep -n 'SNAPSHOT' gradle/libs.versions.toml | sed 's/^/  /'); [ -z "$$snapshots" ] \
		|| { printf 'ERROR: gradle/libs.versions.toml pins SNAPSHOT versions, so the image is not reproducible:\n%s\n' \
			"$$snapshots" >&2; exit 1; }

# readingbat-core comes from Maven Central when Central has it. Otherwise settings.gradle.kts takes it from the local
# Maven repo, and it must be a readingbat-core tag, which is what CI builds it from. Shared by release-check and
# docker-push.
_check-core:
	@[ -n "$(CORE_VERSION)" ] \
		|| { echo "ERROR: could not read the readingbat version from gradle/libs.versions.toml" >&2; exit 1; }
	@code=$$(curl -s -o /dev/null -w '%{http_code}' \
		"$(MAVEN_CENTRAL_URL)/readingbat-core/$(CORE_VERSION)/readingbat-core-$(CORE_VERSION).pom"); \
	case "$$code" in \
		200) ;; \
		404) git ls-remote --exit-code --tags $(CORE_REPO_URL) "refs/tags/$(CORE_VERSION)" >/dev/null \
				|| { echo "ERROR: readingbat-core $(CORE_VERSION) is not on Maven Central, and is not a tag in" \
					"$(CORE_REPO_URL) that CI could build it from" >&2; exit 1; }; \
			for a in readingbat-core readingbat-kotest; do \
				[ -f "$(LOCAL_MAVEN_REPO)/com/readingbat/$$a/$(CORE_VERSION)/$$a-$(CORE_VERSION).jar" ] \
					|| { echo "ERROR: $$a $(CORE_VERSION) is not on Maven Central or in $(LOCAL_MAVEN_REPO);" \
						"run \`make publish-local\` in readingbat-core with tag $(CORE_VERSION) checked out" >&2; exit 1; }; \
			done; \
			echo "NOTE: readingbat-core $(CORE_VERSION) is not on Maven Central, so the image gets the copy in" \
				"$(LOCAL_MAVEN_REPO). It should be built from tag $(CORE_VERSION), as CI's was";; \
		*) echo "ERROR: could not tell whether readingbat-core $(CORE_VERSION) is on Maven Central (HTTP $$code)" >&2; \
			exit 1;; \
	esac

# The tests take a while, so the checkout release-check passed is checked again before anything is pushed.
_confirm-release:
	@[ -n "$(RELEASE_SHA)" ] || { echo "ERROR: _confirm-release is run by make release" >&2; exit 1; }
	@test -z "$$(git status --porcelain)" \
		|| { echo "ERROR: the working tree changed during the release run; nothing was pushed" >&2; exit 1; }
	@[ "$$(git rev-parse HEAD)" = "$(RELEASE_SHA)" ] \
		|| { echo "ERROR: HEAD moved during the release run; nothing was pushed" >&2; exit 1; }
	@echo "About to push $(IMAGE_NAME):$(VERSION) and :latest for $(PLATFORMS),"
	@echo "built from $$(git rev-parse --short HEAD). This replaces :latest on Docker Hub."
	@printf 'Continue? [y/N] ' && read ans && [ "$$ans" = "y" ] || { echo "Nothing pushed."; exit 1; }

# Each step runs only if the one before it passed, so nothing is pushed until the checkout passes release-check,
# a clean run of the full test suite, and the confirmation. After a partial release, finish with the remaining
# targets (docker-push, docker-verify): release-check refuses a version that is already on Docker Hub.
release: ## Gate, test, then push and verify the VERSION image on Docker Hub (asks first)
	$(MAKE) release-check
	$(MAKE) clean
	$(MAKE) tests
	@$(MAKE) --no-print-directory _confirm-release RELEASE_SHA=$(HEAD_SHA)
	$(MAKE) docker-push
	$(MAKE) docker-verify
	@prev=$$(git describe --tags --abbrev=0 --exclude=$(VERSION) 2>/dev/null); \
	echo; \
	echo "Pushed $(IMAGE_NAME):$(VERSION) and :latest. Next:"; \
	echo "  1. Deploy it on Railway: make deploy. If the release changes a setting, set it on the service first"; \
	echo "     (docs/release_notes.md)"; \
	echo "  2. Create the GitHub release if it doesn't exist yet: tag $(VERSION), title v$(VERSION), and a summary"; \
	echo "     ending with **Full Changelog**: $(REPO_URL)/compare/$$prev...$(VERSION)"; \
	echo "     gh release create $(VERSION) --target $(HEAD_SHA) --title v$(VERSION) --notes-file <notes>"
	@command -v say >/dev/null && say "finished app release" || true

# --from-source pulls :latest again; a plain redeploy reuses the image the service already has. docker-verify runs first,
# so what it pulls is this checkout's VERSION, and the digest Railway records says whether it did. The CLI returns as soon
# as Railway accepts the request, without naming the deployment, so this waits for one newer than the last to finish. A
# deployment goes live only once its health check passes; until then, and if it fails, the one before it keeps serving.
deploy: docker-verify ## Deploy VERSION (:latest) to the Railway service, pulling the image again (railway, jq)
	@$(RAILWAY_TARGET); \
	latest() { railway deployment list --json --limit 1 $$target \
		| jq -r '.[0] // empty | "\(.id) \(.status) \(.meta.imageDigest)"'; }; \
	want=$$(docker buildx imagetools inspect $(IMAGE_NAME):$(VERSION) | awk '/^Digest:/ { print $$2; exit }'); \
	set -- $$(latest); before=$$1; \
	[ -n "$$before" ] && [ -n "$$want" ] \
		|| { echo "ERROR: could not read the service's last deployment, or the image's digest" >&2; exit 1; }; \
	echo "Deploying $(IMAGE_NAME):latest ($(VERSION)) to $(RAILWAY_PROJECT)/$(RAILWAY_SERVICE) on Railway"; \
	railway redeploy --from-source --yes $$target || exit 1; \
	tries=0; seen=; \
	while [ $$tries -lt $(DEPLOY_TRIES) ]; do \
		sleep $(DEPLOY_POLL_SECS); tries=$$((tries + 1)); \
		set -- $$(latest); \
		[ -n "$$1" ] && [ "$$1" != "$$before" ] || continue; \
		[ "$$2" = "$$seen" ] || { echo "  $$1: $$2"; seen=$$2; }; \
		case "$$2" in \
			SUCCESS) [ "$$3" = "$$want" ] && { echo "$(VERSION) is live"; exit 0; }; \
				echo "ERROR: the deployment is live, but runs $$3, not $(VERSION)'s $$want" >&2; exit 1;; \
			FAILED|CRASHED|REMOVED|REMOVING|SKIPPED|NEEDS_APPROVAL) \
				echo "ERROR: the deployment is $$2; its log: railway logs $$target $$1" >&2; exit 1;; \
		esac; \
	done; \
	echo "ERROR: the deployment has not finished; check it in Railway" >&2; exit 1
	@command -v say >/dev/null && say "finished app deployment" || true

logs: ## Follow the Railway service's runtime log (railway, jq; Ctrl-C to stop)
	@$(RAILWAY_TARGET); \
	railway logs $$target

# What Railway is running, whatever this checkout says. The server runs :latest, so its version is the Docker Hub tag
# with the digest Railway recorded. Railway builds the monitoring services from a commit on master, so theirs is the tag
# in the FROM line of that commit's Dockerfile, and is unknown until this clone has the commit (git fetch). Railway
# also lists a deployment that is waiting for CI or still starting as active, so only one that is up counts.
railway-versions: ## List the version each Railway service is running, monitoring included (railway, jq)
	@tags=$$(curl -fsS "$(DOCKER_HUB_TAGS_URL)?page_size=100") \
		|| { echo "ERROR: could not read the tags of $(IMAGE_NAME) from Docker Hub" >&2; exit 1; }; \
	tab=$$(printf '\t'); row='%-40s  %-10s  %-16s  %s\n'; \
	printf "$$row" SERVICE VERSION 'DEPLOYED (UTC)' SOURCE; \
	for project in $(RAILWAY_PROJECT) $(RAILWAY_MONITORING_PROJECT); do \
		services=$$(railway status --json --project $$project --environment $(RAILWAY_ENVIRONMENT) | jq -r \
			'.environments.edges[].node | select(.name == "$(RAILWAY_ENVIRONMENT)") | .serviceInstances.edges[].node \
			| .serviceName as $$name | [.activeDeployments[] \
				| select((.status == "SUCCESS" or .status == "SLEEPING") and (.deploymentStopped | not))] \
			| if length == 0 then [$$name, "-", "-", "-", "-", "-"] else .[] | [$$name, \
				(.createdAt[0:16] | sub("T"; " ")), .meta.image // "-", .meta.imageDigest // "-", \
				.meta.commitHash // "-", .meta.rootDirectory // "-"] end | @tsv' | sort -f); \
		[ -n "$$services" ] || { echo "ERROR: could not read the services of the Railway project $$project; is railway" \
			"installed and logged in (railway login), and jq installed?" >&2; exit 1; }; \
		printf '%s\n' "$$services" | while IFS="$$tab" read -r service deployed image digest commit dir; do \
			version=; source=$$image; dir=$${dir#/}; \
			case "$$image $$commit" in \
				"- -") version=-; source="not running";; \
				"- "*) source="$$dir at $$(printf '%.7s' "$$commit")"; \
					version=$$(git show "$$commit:$$dir/Dockerfile" 2>/dev/null \
						| sed -n 's/^FROM  *[^@ ]*:\([^@ ]*\).*/\1/p' | tail -1);; \
				$(IMAGE_NAME):*) version=$$(printf '%s' "$$tags" | jq -r --arg digest "$$digest" \
					'[.results[] | select(.digest == $$digest and .name != "latest") | .name][0] // empty');; \
				*:*) version=$${image##*:};; \
			esac; \
			printf "$$row" "$$project/$$service" "$${version:-unknown}" "$$deployed" "$$source"; \
		done; \
	done

# The certificate is issued to prometheus-proxy for 10 years. The agent checks that name (PROMETHEUS_PROXY_AUTHORITY's
# default) rather than the host it dials, so the certificate doesn't depend on Railway's TCP proxy address.
proxy-cert: ## Write the prometheus-proxy's TLS certificate, key and agent token to secrets/prometheus-proxy (never replaces them)
	@if [ -e $(PROXY_SECRETS_DIR)/proxy.key ]; then \
		echo "ERROR: $(PROXY_SECRETS_DIR) already has a key. Move the directory away to make new ones, and give the" \
			"proxy and the server the new values" >&2; exit 1; \
	fi
	@mkdir -p $(PROXY_SECRETS_DIR) && chmod 700 $(PROXY_SECRETS_DIR)
	@(umask 077; openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj "/CN=prometheus-proxy" \
		-addext "subjectAltName=DNS:prometheus-proxy" \
		-keyout $(PROXY_SECRETS_DIR)/proxy.key -out $(PROXY_SECRETS_DIR)/proxy.crt 2>/dev/null \
		&& openssl rand -hex 32 > $(PROXY_SECRETS_DIR)/agent-token) || exit 1
	@echo "Wrote $(PROXY_SECRETS_DIR)/proxy.crt, proxy.key and agent-token."
	@echo "Railway's variables take one line, so give the certificate and key as base64:"
	@printf '%s\n' "  base64 < $(PROXY_SECRETS_DIR)/proxy.crt | tr -d '\n'   the proxy's CERT_CHAIN_PEM, the server's PROMETHEUS_PROXY_CERT"
	@printf '%s\n' "  base64 < $(PROXY_SECRETS_DIR)/proxy.key | tr -d '\n'   the proxy's PRIVATE_KEY_PEM"
	@echo "  cat $(PROXY_SECRETS_DIR)/agent-token                  the proxy's AGENT_TOKEN, the server's PROMETHEUS_AGENT_TOKEN"

monitoring-up: ## Run the monitoring stack locally: the proxy's dashboard and /screens on :8094 (DASHBOARD_PASSWORD), Grafana on :3300, Prometheus on :9090, the agent port on :50051
	@[ -e $(PROXY_SECRETS_DIR)/proxy.key ] || { echo "ERROR: run make proxy-cert first" >&2; exit 1; }
	@[ -n "$$DASHBOARD_PASSWORD" ] || { echo "ERROR: set DASHBOARD_PASSWORD, the login of the proxy's dashboard and" \
		"its screens page: read -rs DASHBOARD_PASSWORD && export DASHBOARD_PASSWORD" >&2; exit 1; }
	@AGENT_TOKEN="$$(cat $(PROXY_SECRETS_DIR)/agent-token)" \
		CERT_CHAIN_PEM="$$(cat $(PROXY_SECRETS_DIR)/proxy.crt)" \
		PRIVATE_KEY_PEM="$$(cat $(PROXY_SECRETS_DIR)/proxy.key)" \
		$(MONITORING_COMPOSE) up --build --detach
	@echo "The proxy's screens: http://localhost:8094/screens, and its dashboard: http://localhost:8094/dashboard" \
		"($${DASHBOARD_USERNAME:-admin}, and DASHBOARD_PASSWORD)"
	@echo "Grafana: http://localhost:3300 (admin / admin, or GF_SECURITY_ADMIN_PASSWORD). Prometheus: http://localhost:9090"
	@echo "To send it the server's metrics (readingbat-core 3.7.0 on), run make run with:"
	@echo "  PROMETHEUS_PROXY=127.0.0.1:50051"
	@echo "  PROMETHEUS_AGENT_TOKEN=\$$(cat $(PROXY_SECRETS_DIR)/agent-token)"
	@printf '%s\n' "  PROMETHEUS_PROXY_CERT=\$$(base64 < $(PROXY_SECRETS_DIR)/proxy.crt | tr -d '\n')"

monitoring-down: ## Stop the local monitoring stack (its Prometheus and Grafana data are kept)
	@$(MONITORING_COMPOSE) down

# The proxy's image stays at the prometheus-proxy version readingbat-core's agent is built with, which the site's catalog
# doesn't name, so the version is given: make proxy-image PROXY_VERSION=4.8.0. Each release ships the two dashboards
# that read its metrics, which move with it. The three files are fetched into a directory of their own first, so a
# failed download changes nothing.
proxy-image: ## Move the proxy's image, pinned to its digest, and its two Grafana dashboards to PROXY_VERSION
	@version='$(PROXY_VERSION)'; \
	[ -n "$$version" ] || { echo "ERROR: give the version: make proxy-image PROXY_VERSION=x.y.z, the prometheus-proxy" \
		"in readingbat-core's gradle/libs.versions.toml" >&2; exit 1; }; \
	digest=$$(docker buildx imagetools inspect "$(PROXY_IMAGE):$$version" --format '{{.Manifest.Digest}}') \
		&& case "$$digest" in sha256:*) ;; *) false ;; esac \
		|| { echo "ERROR: no $(PROXY_IMAGE):$$version image to pin" >&2; exit 1; }; \
	tmp=$$(mktemp -d) || exit 1; \
	release=https://raw.githubusercontent.com/pambrose/prometheus-proxy/$$version/grafana; \
	curl -fsSL -o "$$tmp/proxy.json" "$$release/prometheus-proxy.json" \
		&& curl -fsSL -o "$$tmp/agents.json" "$$release/prometheus-agents.json" \
		&& sed "s|^FROM $(PROXY_IMAGE):.*|FROM $(PROXY_IMAGE):$$version@$$digest|" monitoring/proxy/Dockerfile \
			> "$$tmp/Dockerfile" \
		&& cp "$$tmp/Dockerfile" monitoring/proxy/Dockerfile \
		&& cp "$$tmp/proxy.json" $(PROXY_DASHBOARDS)/PrometheusProxyDashboard.json \
		&& cp "$$tmp/agents.json" $(PROXY_DASHBOARDS)/PrometheusAgentsDashboard.json; \
	status=$$?; \
	rm -f "$$tmp/proxy.json" "$$tmp/agents.json" "$$tmp/Dockerfile"; rmdir "$$tmp"; \
	[ $$status -eq 0 ] || { echo "ERROR: could not fetch prometheus-proxy $$version's Grafana dashboards" >&2; exit 1; }; \
	echo "monitoring/proxy/Dockerfile: $(PROXY_IMAGE):$$version@$$digest"; \
	echo "$(PROXY_DASHBOARDS): PrometheusProxyDashboard.json and PrometheusAgentsDashboard.json from $$version"

upgrade-wrapper: _require-gradle-version ## Upgrade the Gradle wrapper to the catalog version
	# Gradle's documented upgrade procedure: the first run rewrites
	# gradle-wrapper.properties using the *old* wrapper jar; the second run
	# regenerates the wrapper itself with the new version.
	./gradlew wrapper --gradle-version=$(GRADLE_VERSION) --distribution-type=bin
	./gradlew wrapper --gradle-version=$(GRADLE_VERSION) --distribution-type=bin

_require-version:
	@[ -n "$(VERSION)" ] || { echo "ERROR: Could not determine project version from gradle.properties" >&2; exit 1; }

_require-final-version: _require-version
	@case "$(VERSION)" in *SNAPSHOT*|*-rc*|*-beta*|*-alpha*) \
		echo "ERROR: $(VERSION) is a pre-release; only final versions are pushed as :latest" >&2; exit 1;; esac

_require-gradle-version:
	@[ -n "$(GRADLE_VERSION)" ] || { echo "ERROR: Could not determine gradle version from gradle/libs.versions.toml" >&2; exit 1; }
