# Prometheus on Railway (docs/monitoring.md), with its scrape configuration built in. Its data lives on the volume
# Railway mounts at /prometheus.
FROM prom/prometheus:v3.17.0@sha256:a6f2ddb4d32d78318cb4b13444db5bc15121785be19b74599ae1067a9a20761c

COPY prometheus.yml /etc/prometheus/prometheus.yml

# 90 days, and never more than 4 GB, which leaves room on a 5 GB volume: one server's metrics take a few MB a day.
# ":9090" listens on IPv4 and IPv6, either of which Railway's private network may use.
CMD ["--config.file=/etc/prometheus/prometheus.yml", \
     "--storage.tsdb.path=/prometheus", \
     "--storage.tsdb.retention.time=90d", \
     "--storage.tsdb.retention.size=4GB", \
     "--web.listen-address=:9090"]
