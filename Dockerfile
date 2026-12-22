# Pinned to the multi-arch index digest so a rebuild of the same version gets the same JDK;
# Dependabot (.github/dependabot.yml) proposes the digest bumps that keep the base image patched.
FROM eclipse-temurin:25-jdk-alpine@sha256:22edbb1021420ae6e248519d1af07577742314d67d4c60fcbb2e285b7e47fa78
LABEL maintainer="Paul Ambrose <pambrose@mac.com>"

# Define the user to use in this instance to prevent using root that even in a container, can be a security risk.
ENV APPLICATION_USER=readingbat

# The config file readingbat-core reads. The name is its own: the Prometheus agent it embeds doesn't read it.
ENV AGENT_CONFIG=/app/src/main/resources/application.conf

# Capture a heap dump if the JVM dies of an OOM: a dump taken at the moment it happens is the only
# thing that says what was holding memory, and the flags cost nothing until then. /app/dumps is a
# mount point -- without a volume behind it the dump dies with the container. Note a dump is roughly
# the size of the live heap, and MaxRAMPercentage below allows 60% of the machine's RAM.
# ExitOnOutOfMemoryError then exits (after the dump is written) rather than leaving a JVM that has
# lost a thread to the OOM serving traffic; the restart policy brings up a fresh one. The JVM will
# not overwrite an existing java_pid1.hprof, so move each dump off the volume once retrieved, or the
# next OOM writes none.
ENV JAVA_TOOL_OPTIONS="-XX:+HeapDumpOnOutOfMemoryError -XX:HeapDumpPath=/app/dumps -XX:+ExitOnOutOfMemoryError"

# Clear the base image's fixable critical and high CVEs: take the patched zlib, OpenSSL and busybox
# from Alpine's repo ahead of a Temurin rebuild, and drop binutils, which Temurin ships for jlink and
# nothing here runs. freetype, libpng and apk use zlib, and apk, busybox's wget and coreutils use
# OpenSSL. The JDK bundles its own zlib and does TLS in Java, so the server uses neither. busybox is
# the shell and the HEALTHCHECK's wget. Their versions then follow the build date rather than the
# digest. Re-check each on a digest bump: once the base image carries a fix, its upgrade is a no-op
# and can go.
RUN apk upgrade --no-cache zlib openssl libssl3 libcrypto3 busybox busybox-binsh ssl_client \
  && apk del --no-cache binutils

# Add the user and give it the dumps directory, the only place the server writes. Everything else
# under /app stays owned by root, so the server cannot modify its own jar, config, or Content.kt.
RUN adduser -D -H $APPLICATION_USER && mkdir -p /app/dumps && chown $APPLICATION_USER:$APPLICATION_USER /app/dumps

COPY src/main/kotlin/Content.kt /app/src/main/kotlin/Content.kt
COPY src/main/resources /app/src/main/resources
COPY jmx /app/jmx
COPY build/libs/server.jar /app/server.jar
WORKDIR /app

# Mark this container to use the specified $APPLICATION_USER
USER $APPLICATION_USER

# 8080 the server, 8081 the JMX exporter. The agent serves the metrics through its proxy, so they need no port of
# their own, and its admin server (8093) listens only on the loopback address.
EXPOSE 8080 8081

# Shell form so the check follows the PORT override that application.conf honors.
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD wget -qO /dev/null "http://localhost:${PORT:-8080}/ping" || exit 1

# Launch java to execute the jar with defaults intended for containers.
# The heap gets 60% of RAM because evaluating every challenge, as readingbat-core does after an upgrade, takes about
# 450 MB outside it. At 75% that reached the limit of a 2 GB machine, where the kernel would kill the server.
# The JMX exporter jar is vendored in jmx/, so `make versions` does not see it; check
# https://github.com/prometheus/jmx_exporter/releases when refreshing dependencies.
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=60", "-Dkotlin.script.classpath=/app/server.jar", "-Dlogback.configurationFile=/app/src/main/resources/logback.xml", "-javaagent:/app/jmx/jmx_prometheus_javaagent-1.7.0.jar=8081:/app/jmx/config.yaml", "-jar", "/app/server.jar"]
