# Monitoring the review service (Prometheus + Grafana) — design

Issue: Rnamrata/code-review-backend#34. Repo: **chatbot-frontend (Lens)**, which holds the compose file.

## Why

code-review-backend already serves Prometheus metrics at `GET /metrics`, but nothing collects or
shows them. A live dashboard of reviews, review times and analyzer failures shows how the service
behaves, and is a learning and portfolio piece. It is not production alerting.

## Goals

- `docker --context kiri compose --profile monitoring up -d` starts Prometheus and Grafana next to
  the three services; plain `up -d` is unchanged.
- A Grafana dashboard, kept in the repo and loaded on start, shows the review service's main numbers.
- The README says how to start it and where to open it.

## Non-goals

- Alerting, and metrics from llm-chatbot or Lens.
- Any change to the services' code: the metrics already exist.

## Anti-goals

- Exposing `/metrics`, Prometheus or Grafana beyond this machine.
- Making the normal stack slower to start or depend on monitoring.

## Approaches

- **A. A `monitoring` profile in Lens's `compose.yaml`** — *chosen.* One file, one flag; Prometheus
  sits on the same network as code-review-backend, which publishes no ports.
- B. A separate `compose.monitoring.yaml` used with `-f`. Same result, more typing every time.
- C. Hosted Grafana/Prometheus. Against keeping everything local.

## Design

- **Prometheus** (pinned image), profile `monitoring`: scrapes `code-review-backend:4000/metrics`
  every 15 s; 15 days kept in a `prometheus-data` volume; port `127.0.0.1:9090`. Config in
  `monitoring/prometheus.yml`.
- **Grafana** (pinned image), profile `monitoring`: port `127.0.0.1:3030` (`GRAFANA_PORT` to change it; Prometheus: `PROMETHEUS_PORT`); anonymous read-only
  (Viewer) access, no login form needed to look; Prometheus provisioned as the default data source;
  dashboards provisioned from `monitoring/grafana/dashboards/`. Data in a `grafana-data` volume.
- **Dashboard "Code review service"** (about 8 panels): reviews per minute by outcome; p50/p95
  review time; p95 time per analyzer; analyzer failures by reason; findings by severity (and by
  source); HTTP requests by route and status, with 429s; process memory and event-loop lag.
- **Checks in CI:** `promtool check config` on the Prometheus file, the dashboard JSON parses, and
  `docker compose --profile monitoring config` succeeds.
- **README:** a short "Monitoring" subsection under "In containers": start, open, stop
  (`down` needs the same `--profile monitoring`), and that the panels only move while reviews run.

## Left to the builder

Exact image versions, panel layout and queries, Grafana provisioning file names, and how the CI
checks run (a container for promtool is fine).
