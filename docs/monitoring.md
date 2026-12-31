# Prometheus and Grafana on Railway

Prometheus and Grafana run on [Railway](https://railway.com), in the `readingbat-prometheus` project, beside a
[prometheus-proxy](https://github.com/pambrose/prometheus-proxy). The server, in Railway's `readingbat` project, runs
the proxy's agent inside it. This page says how the pieces connect, how they were set up, how to change or rotate them,
and what to check when the dashboards go blank.

The stack replaces the metrics machine, `metrics.readingbat.com` (`machines/prometheus` and `machines/grafana`), once
the app points its agent here (step 4 below). Until then the machine keeps running as before.

## How the metrics travel

```mermaid
flowchart LR
  subgraph SRV[Railway project readingbat]
    App[ReadingBat server] --- Agent[embedded agent]
  end
  subgraph RW[Railway project readingbat-prometheus]
    Screens[screens: Caddy]
    Proxy[prometheus-proxy]
    Prom[Prometheus]
    Graf[Grafana]
  end
  Agent -->|gRPC, TLS + token, through Railway's TCP proxy| Proxy
  Prom -->|private network: /agent_metrics, /jmx_metrics, /readingbat_agent_metrics| Proxy
  Graf -->|private network| Prom
  Graf -->|webhook| Slack
  You[You] -->|HTTPS| Screens
  Screens -->|private network: /grafana/| Graf
  Screens -->|private network: the dashboard and /screens| Proxy
```

- **The agent dials out.** readingbat-core (3.7.0 on) embeds the agent with prometheus-proxy's Ktor plugin, set up by
  `prometheus-proxy.agent` in `application.conf`. It holds one connection open to the proxy. When Prometheus scrapes the
  proxy's `/agent_metrics`, the proxy asks the agent, which reads the server's metrics inside the server and sends them
  back. The JMX exporter's metrics come through `/jmx_metrics`, and the agent's own through `/readingbat_agent_metrics`,
  for the Prometheus Agents dashboard.
- **Every replica answers.** The paths are consolidated: each replica's agent registers them, and the proxy asks every
  one and joins their answers. readingbat-core's series carry `agent_id`, the server process's id, which tells the
  replicas apart. The JMX exporter's carry none, so with more than one replica they collide.
- **The link uses a public address.** Railway's private network doesn't cross projects, and its HTTPS domains cannot
  carry gRPC, so the agent reaches the proxy through Railway's TCP proxy, which adds no encryption. The proxy has a
  certificate of its own (`make proxy-cert`), which the agent trusts, and a token, which the agent presents. The proxy
  refuses to start without both.
- **One public address, behind two logins.** The `screens` service, Caddy, holds the stack's one domain,
  `screens.readingbat.com`: it sends `/grafana/` to Grafana and everything else to the proxy's dashboard,
  whose screens page, `/screens`, shows the dashboard, each replica's agent and Grafana, each in a tab. Grafana and the
  dashboard each keep their own login. Everything else, Prometheus and the proxy's scrape and metrics ports included,
  is reached only over Railway's private network, as `prometheus.railway.internal`, `prometheus-proxy.railway.internal`
  and `grafana.railway.internal`.

## What is in the repository

Everything Railway builds is in `monitoring/`, one folder per service, each with its `Dockerfile`:

| Folder | Service | What it holds |
|---|---|---|
| `monitoring/proxy` | `prometheus-proxy` | The published prometheus-proxy image with `proxy.conf`, which takes the TLS certificate, its key, the agent token, the dashboard's password and the addresses of the screens page and Grafana from the service's variables, and refuses to start without one. `proxy-local.conf` is the local stack's, with Prometheus added to the screens page |
| `monitoring/prometheus` | `prometheus` | `prometheus.yml`: a scrape every 30 seconds of the server's metrics (`/agent_metrics`), the JMX exporter's (`/jmx_metrics`), the agent's own (`/readingbat_agent_metrics`), and the proxy's own. Data kept 90 days, up to 4 GB |
| `monitoring/grafana` | `grafana` | The Prometheus data source, the three dashboards (`dashboards/`: ReadingBat, and the proxy's and the agents' from the prometheus-proxy release), and the Slack contact point and alert rules (`provisioning/alerting/`). The `Dockerfile` lets only the screens page frame Grafana |
| `monitoring/screens` | `screens` | Caddy, pinned by digest, with a `Caddyfile` that sends `/grafana/` to `grafana.railway.internal:3000` and the rest to `prometheus-proxy.railway.internal:8094`. Railway's edge terminates TLS in front of it |

`monitoring/docker-compose.yml` runs the proxy, Prometheus and Grafana on your laptop (see
[Trying a change locally](#trying-a-change-locally)). On `localhost` they share a site already, so it has no `screens`.

### The dashboards

| Dashboard | What it shows |
|---|---|
| ReadingBat | readingbat-core's meters: page requests by language and by sign-in, page build time by endpoint, active users, WebSocket connections and updates, challenge parsing and GitHub reads, the caches, and each replica's heap, collections, CPU and threads |
| Prometheus Proxy | The proxy: its agents, paths and scrapes. Each path's link on the proxy's dashboard opens it on that path |
| Prometheus Agents | Each agent's connection and scrapes, from `/readingbat_agent_metrics` |

### The alerts

Grafana sends these to Slack. The thresholds are starting values, in `provisioning/alerting/rules.yaml`.

| Alert | Fires when | For |
|---|---|---|
| ReadingBat metrics unreachable | Prometheus has no metrics from the server: it is down, or its agent has lost the proxy | 5 minutes |
| prometheus-proxy down | Prometheus cannot reach the proxy | 5 minutes |
| ReadingBat memory pressure | Over 80% of a replica's heap is still in use after collections | 10 minutes |
| ReadingBat slow pages | Pages average over 2 seconds to build | 15 minutes |

A problem that goes on is repeated every 4 hours. The first fires until the app's agent dials this proxy (step 4).

## How it was set up

### 1. The certificate, the token and the passwords

```bash
make proxy-cert
```

It writes `secrets/prometheus-proxy/proxy.crt`, `proxy.key` and `agent-token`, and refuses to replace ones already
there. The certificate is issued to the name `prometheus-proxy` for 10 years. The agent checks that name rather than
the host it dials, so the certificate does not depend on Railway's hostname. It prints how to copy each value as one
line, which is what Railway's variables and the app's settings take. The dashboard's password is in
`secrets/prometheus-proxy/dashboard-password` (`openssl rand -base64 24`) and Grafana's `admin` password in
`secrets/grafana/admin-password` (`openssl rand -hex 16`).

### 2. The Railway project

The `readingbat-prometheus` project has four services. **Their names matter**: `prometheus-proxy`, `prometheus`,
`grafana` and `screens` give the private network names the configuration uses.

| Setting | `prometheus-proxy` | `prometheus` | `grafana` | `screens` |
|---|---|---|---|---|
| Root Directory | `/monitoring/proxy` | `/monitoring/prometheus` | `/monitoring/grafana` | `/monitoring/screens` |
| Watch Paths | `/monitoring/proxy/**` | `/monitoring/prometheus/**` | `/monitoring/grafana/**` | `/monitoring/screens/**` |
| Volume | none | 5 GB at `/prometheus` | 5 GB at `/var/lib/grafana` | none |
| Public networking | TCP Proxy to port `50051` | none | none | `screens.readingbat.com`, to port `8080` |

Railway finds the `Dockerfile` in the root directory by itself, and the watch paths keep a commit elsewhere in the
repository from redeploying the stack. Each service builds from `readingbat/readingbat-site`'s `master`, with **Wait
for CI** on in its source settings, so a merge that touches a service's folder deploys it once the commit's checks
pass. That needs Railway's GitHub app installed on the `readingbat` organization, with access to the repository. The
services were connected before the app was, and Railway gave three of them no push trigger: they deployed only by hand
until one was added. So when a merge into `master` doesn't deploy the service whose folder it changed, check that
service's push trigger first; connecting its source again recreates it. Before `monitoring/` was on `master`, each was
deployed from a checkout's folder instead:

```bash
railway up monitoring/proxy --path-as-root --project <project id> --environment production --service prometheus-proxy
```

### 3. The variables

| Service | Variable | Value |
|---|---|---|
| `prometheus-proxy` | `AGENT_TOKEN` | `secrets/prometheus-proxy/agent-token` |
| | `CERT_CHAIN_PEM` | `proxy.crt`, as one line of base64 |
| | `PRIVATE_KEY_PEM` | `proxy.key`, as one line of base64 |
| | `DASHBOARD_PASSWORD` | `secrets/prometheus-proxy/dashboard-password`, the password of the dashboard and its screens page |
| | `DASHBOARD_USERNAME` | their username, `admin` without it |
| | `SCREENS_HOST` | `screens.readingbat.com`, the one name the dashboard answers to |
| | `GRAFANA_URL` | `https://screens.readingbat.com/grafana`, for Grafana's tab in the screens page and the paths' links |
| `prometheus` | `RAILWAY_RUN_UID` | `0`: Railway mounts volumes owned by root, and Prometheus otherwise runs as `nobody` |
| `grafana` | `RAILWAY_RUN_UID` | `0`, for the same reason |
| | `GF_SECURITY_ADMIN_PASSWORD` | `secrets/grafana/admin-password`. Grafana sets it only when it first creates its database; change it in Grafana after that |
| | `GF_SERVER_ROOT_URL` | `https://screens.readingbat.com/grafana/`, so its links and the alerts' point there |
| | `GF_SERVER_SERVE_FROM_SUB_PATH` | `true`: Grafana serves itself from `/grafana/`, where the `screens` service sends it |
| | `GF_SECURITY_COOKIE_SAMESITE`, `GF_SECURITY_COOKIE_SECURE` | `lax` and `true` |
| | `SCREENS_ORIGIN` | `https://screens.readingbat.com`, the one page that may frame Grafana |
| | `SLACK_WEBHOOK_URL` | A Slack incoming webhook for the channel the alerts go to. Grafana does not start without it |

Sign-up and anonymous access are turned off in the image.

### 4. Point the app at the proxy

This needs readingbat-core 3.7.0 or later in the image: earlier agents read other settings and speak to the old proxy.
On the `readingbat` service of the `readingbat` project, under `Variables`:

| Variable | Value |
|---|---|
| `PROMETHEUS_PROXY` | The TCP proxy's address, `<host>.proxy.rlwy.net:<port>`, from the `prometheus-proxy` service's settings |
| `PROMETHEUS_AGENT_TOKEN` | The same token as the proxy's `AGENT_TOKEN` |
| `PROMETHEUS_PROXY_CERT` | The same one line as the proxy's `CERT_CHAIN_PEM` |

Railway holds them as staged changes until you press **Deploy**. When they go with a new image, set them as
[the runbook](release_notes.md#a-release-that-changes-the-servers-settings) describes instead, so that both go live in
one deployment.

### 5. Check it

- **The proxy's log** (Railway) shows each replica's agent connecting and registering its paths.
- **Grafana**, at `https://screens.readingbat.com/grafana/` and signed in as `admin`, has a ReadingBat
  folder with the three dashboards, and they show data within a minute.
- **Explore** in Grafana, `up{job="readingbat"}`, shows 1.
- **The screens page**, `https://screens.readingbat.com/screens`, asks for `DASHBOARD_USERNAME` and
  `DASHBOARD_PASSWORD`, then shows each replica's agent among its tabs.

Then retire the metrics machine.

## Changing and rotating

`make railway-versions` lists the version each service is running, and the commit Railway built it from.

| What | How |
|---|---|
| A service's image or configuration | Change its folder under `monitoring/` and merge it. Railway deploys the service once CI passes on `master`, so set any variable the change newly needs on the service first |
| A dashboard | Change it in Grafana, export its JSON over the file in `monitoring/grafana/dashboards/`, and commit it. Grafana does not keep changes made to a provisioned dashboard |
| An alert or its threshold | Edit `monitoring/grafana/provisioning/alerting/rules.yaml` and commit it |
| The dashboard's username or password | Set the proxy's `DASHBOARD_USERNAME` or `DASHBOARD_PASSWORD`. The proxy restarts with it, and asks everyone to sign in again |
| The token | `openssl rand -hex 32`, then set it as the proxy's `AGENT_TOKEN` and the app's `PROMETHEUS_AGENT_TOKEN`. Metrics stop between the two changes |
| The certificate | Move `secrets/prometheus-proxy` away, run `make proxy-cert`, and set the three values again (keep the dashboard's password). The app's next deployment trusts only the new certificate |
| The proxy's version | Keep it at the prometheus-proxy version readingbat-core's agent is built with. `make proxy-image PROXY_VERSION=x.y.z` points `monitoring/proxy/Dockerfile` at that release's image, pinned to its digest, and copies its two Grafana dashboards over `PrometheusProxyDashboard.json` and `PrometheusAgentsDashboard.json` |

## When the dashboards are blank

| Symptom | Look at |
|---|---|
| The app's log (`make logs`) repeats `Disconnected from proxy at …`, and the first attempt's warning says `UNAUTHENTICATED: Missing or invalid agent token` | The app's `PROMETHEUS_AGENT_TOKEN` is not the proxy's `AGENT_TOKEN`. The proxy refuses the agent without logging it, and the agent logs why only for its first attempt |
| The app's log shows the agent failing a TLS handshake | `PROMETHEUS_PROXY_CERT` is not the proxy's certificate, or `PROMETHEUS_PROXY_AUTHORITY` is set to a name not in it |
| `up{job="readingbat"}` is 0 and the proxy's log has `Invalid path request /agent_metrics` | No agent is connected: the app is down, or its agent cannot reach the proxy. Check `PROMETHEUS_PROXY` against the TCP proxy's address |
| `up{job="readingbat-agent"}` is 0 while `up{job="readingbat"}` is 1 | The app runs a readingbat-core before 3.7.0, which has no `/readingbat_agent_metrics` |
| `up{job="prometheus-proxy"}` is 0 too | The proxy service is down. Its deploy log says why: a variable it is missing shows as `Could not resolve substitution to a value: ${AGENT_TOKEN}`, naming it |
| Prometheus's targets say `lookup prometheus-proxy.railway.internal … no such host` | The proxy service was renamed after it was created. Railway keeps a service's first name for its private network: set it back under the service's Private Networking, or with `railway private-network update -s prometheus-proxy prometheus-proxy` |
| Prometheus or Grafana restarts with `permission denied` | `RAILWAY_RUN_UID=0` is missing |

## Trying a change locally

`make monitoring-up` builds and runs the proxy, Prometheus and Grafana on your laptop from the same folders, with
Grafana on <http://localhost:3300>, Prometheus on <http://localhost:9090>, the proxy's dashboard and screens page on
<http://localhost:8094>, and its agent port on `127.0.0.1:50051`. It takes the certificate and token from
`make proxy-cert`, and prints the settings that send `make run`'s metrics to it. `make monitoring-down` stops it, keeping
its data.

It needs `DASHBOARD_PASSWORD`, the password of the proxy's own dashboard, and refuses to start without it. Read it with
`read -rs DASHBOARD_PASSWORD && export DASHBOARD_PASSWORD`, which keeps it out of the shell's history. Locally the proxy
runs `monitoring/proxy/proxy-local.conf`, which is Railway's `proxy.conf` with a Prometheus tab added to the screens
page.
