# The prometheus-proxy that the server's embedded agent dials, on Railway (docs/monitoring.md): the published image,
# with this service's configuration. The proxy takes its TLS certificate and key from CERT_CHAIN_PEM and
# PRIVATE_KEY_PEM, and the agents' token from AGENT_TOKEN, so nothing has to write them to files first. Keep it at the
# prometheus-proxy version readingbat-core's agent is built with (prometheus-proxy in readingbat-core's
# gradle/libs.versions.toml): make proxy-image PROXY_VERSION=x.y.z moves this line, pinned to the image's digest, and
# the two Grafana dashboards that come with each release.
FROM pambrose/prometheus-proxy:4.11.0@sha256:cc603ee830a83a7663f50d9add59b8b56ea4f1f5d0dabf052e96c42c921e7c34

COPY proxy.conf /app/proxy.conf
ENV PROXY_CONFIG=/app/proxy.conf

# 8080: scrapes, from Prometheus on Railway's private network. 8082: the proxy's own metrics. 8092: its /ping.
# 8094: its dashboard and screens page, which the screens service fronts. 50051: the agents' gRPC connections, which
# Railway's TCP proxy brings in from the internet.
EXPOSE 8080 8082 8092 8094 50051
