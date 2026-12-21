# Grafana on Railway (docs/monitoring.md), with its data source, the dashboards and the Slack alerts built in. Its own
# database lives on the volume Railway mounts at /var/lib/grafana, so the dashboards go elsewhere: the volume would hide
# anything the image put there.
FROM grafana/grafana:13.3.1@sha256:0615ec4fbd4072004b7d86b46ded63013a74b7d6eb1119273dd89e8fa25c13cf

COPY provisioning /etc/grafana/provisioning
COPY dashboards /etc/grafana/dashboards

ENV GF_USERS_ALLOW_SIGN_UP=false \
    GF_AUTH_ANONYMOUS_ENABLED=false \
    GF_ANALYTICS_REPORTING_ENABLED=false \
    GF_ANALYTICS_CHECK_FOR_UPDATES=false

# The prometheus-proxy's screens page, /screens, shows Grafana in a frame, which Grafana refuses by default. Only that
# page's origin may frame it, SCREENS_ORIGIN (http://localhost:8094 in the local stack, the screens service's domain on
# Railway), by the frame-ancestors of a content security policy that is otherwise Grafana 13's default template. Without
# SCREENS_ORIGIN, only Grafana's own pages may frame it. Grafana fills in $__env{SCREENS_ORIGIN} as it starts; the \$
# keeps Docker from filling in that and the template's own variables first. Its login works in the frame only on the
# same site as the page, a scheme and a registered domain, which is why the screens service serves both
ENV GF_SECURITY_ALLOW_EMBEDDING=true \
    GF_SECURITY_CONTENT_SECURITY_POLICY=true \
    GF_SECURITY_CONTENT_SECURITY_POLICY_TEMPLATE="script-src 'self' 'unsafe-eval' 'unsafe-inline' 'strict-dynamic' \$NONCE;object-src 'none';font-src 'self';style-src 'self' 'unsafe-inline' blob:;img-src * data: blob:;base-uri 'self';connect-src 'self' grafana.com *.cartocdn.com ws://\$ROOT_PATH wss://\$ROOT_PATH;manifest-src 'self';media-src 'none';form-action 'self' \$FORM_ACTION_ADDITIONAL_HOSTS;frame-ancestors 'self' \$__env{SCREENS_ORIGIN};"
