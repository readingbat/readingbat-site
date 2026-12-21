# The one public address of the prometheus-proxy's dashboard and screens page and of Grafana on Railway
# (docs/monitoring.md): Caddy sends /grafana/ to Grafana and the rest to the proxy's dashboard, over Railway's private
# network. On one origin, Grafana's login works in the screens page's frame in every browser. On two *.up.railway.app
# domains, which are separate sites (up.railway.app is on the public suffix list), Safari drops Grafana's session
# cookie in the frame. Railway's edge terminates TLS in front of it.
FROM caddy:2.11.9@sha256:4851e54a46b206517c574821bb5cc67f170d2156041e9fbc4c9193b45e84a75b

COPY Caddyfile /etc/caddy/Caddyfile

# The port Railway's domain targets
EXPOSE 8080
