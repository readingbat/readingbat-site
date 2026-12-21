# The one public address of the prometheus-proxy's dashboard and screens page and of Grafana on Railway
# (docs/monitoring.md): Caddy sends /grafana/ to Grafana and the rest to the proxy's dashboard, over Railway's private
# network. On one origin, Grafana's login works in the screens page's frame in every browser. On two *.up.railway.app
# domains, which are separate sites (up.railway.app is on the public suffix list), Safari drops Grafana's session
# cookie in the frame. Railway's edge terminates TLS in front of it.
FROM caddy:2.11.9@sha256:ba5419d52b77fc3e52d78418342ed27f009d9d36dbae790d12a5dfbbde1b4ab7

COPY Caddyfile /etc/caddy/Caddyfile

# The port Railway's domain targets
EXPOSE 8080
