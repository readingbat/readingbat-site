# The prometheus-proxy that the server's embedded agent dials, on Railway (docs/monitoring.md): the published image,
# with this service's configuration. The proxy takes its TLS certificate and key from CERT_CHAIN_PEM and
# PRIVATE_KEY_PEM, and the agents' token from AGENT_TOKEN, so nothing has to write them to files first. Keep it at the
# prometheus-proxy version readingbat-core's agent is built with (prometheus-proxy in readingbat-core's
# gradle/libs.versions.toml): make proxy-image PROXY_VERSION=x.y.z moves this line, pinned to the image's digest, and
# the two Grafana dashboards that come with each release.
FROM pambrose/prometheus-proxy:4.8.0@sha256:c0af6806dbd4a8983442b97e80b4e31499a2ce75448975d82fee48691f73d374

COPY proxy.conf /app/proxy.conf
ENV PROXY_CONFIG=/app/proxy.conf

# 8080: scrapes, from Prometheus on Railway's private network. 8082: the proxy's own metrics. 8092: its /ping.
# 8094: its dashboard and screens page, which the screens service fronts. 50051: the agents' gRPC connections, which
# Railway's TCP proxy brings in from the internet.
EXPOSE 8080 8082 8092 8094 50051
