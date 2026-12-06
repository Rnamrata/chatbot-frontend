# Monitoring (Prometheus + Grafana) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An optional `monitoring` compose profile in Lens that runs Prometheus and Grafana, with a provisioned dashboard for code-review-backend's existing `/metrics`.

**Architecture:** Two pinned images added to `compose.yaml` under `profiles: [monitoring]`. Prometheus scrapes `code-review-backend:4000` on the compose network; Grafana gets its data source and dashboard from files in `monitoring/`. CI checks the files; no service code changes.

**Tech Stack:** Docker Compose profiles, Prometheus v3.5.0, Grafana 12.1.0, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-06-monitoring-design.md`

## Global Constraints

- Images pinned: `prom/prometheus:v3.5.0`, `grafana/grafana:12.1.0`.
- Ports bound to localhost only: `127.0.0.1:9090` (Prometheus), `127.0.0.1:3030` (Grafana; ports overridable with `GRAFANA_PORT`, `PROMETHEUS_PORT`).
- Scrape interval 15 s; retention 15 days; volumes `prometheus-data`, `grafana-data`.
- Grafana: anonymous access with role Viewer; Prometheus as the default data source.
- Plain `docker compose up -d` must start exactly the three services it starts today.
- Metric names are the ones in code-review-backend `src/services/metrics.service.ts`:
  `reviews_total{outcome}`, `review_duration_seconds`, `analyzer_duration_seconds{analyzer}`,
  `analyzer_failures_total{analyzer,reason}`, `findings_total{source,severity}`,
  `http_requests_total{method,route,status}`, `http_request_duration_seconds`, `rate_limited_total`,
  and prom-client defaults (`process_resident_memory_bytes`, `nodejs_eventloop_lag_seconds`).

## Review Focus

- Plain `up -d` without the profile: still only lens, llm-chatbot, code-review-backend (Task 1 check).
- `down` without `--profile monitoring` leaves Prometheus/Grafana running: README must say to pass the flag (Task 3).
- code-review-backend down or restarting: Prometheus shows the target down, Grafana panels show "No data", nothing crashes (Task 3 manual check).
- Grafana restarted: the dashboard and data source come back from files, not from clicks (Task 2 check after a restart).
- Ports not reachable from other machines: `docker compose port` shows `127.0.0.1` (Task 1 and 2 checks).

---

### Task 1: Prometheus service and config

**Files:**
- Create: `monitoring/prometheus.yml`
- Modify: `compose.yaml` (new `prometheus` service, `prometheus-data` volume, header comment lines)
- Modify: `.github/workflows/ci.yml` (new `monitoring` job)

**Interfaces:**
- Produces: service `prometheus` at `http://prometheus:9090` on the compose network (Task 2's data source URL); scrape job name `code-review-backend`.

- [ ] **Step 1: Write the check that fails** — CI job `monitoring` (ubuntu-latest) with steps:
  `docker run --rm -v "$PWD/monitoring:/m:ro" --entrypoint promtool prom/prometheus:v3.5.0 check config /m/prometheus.yml`
  and `docker compose --profile monitoring config --quiet`, and
  `test "$(docker compose config --services | sort | tr '\n' ' ')" = "code-review-backend lens llm-chatbot "`.
- [ ] **Step 2: Run the promtool command locally** (Kiri context). Expected: fails, file missing.
- [ ] **Step 3: Write `monitoring/prometheus.yml`**: `global.scrape_interval: 15s`, one job `code-review-backend`, target `code-review-backend:4000`, `metrics_path: /metrics`.
- [ ] **Step 4: Add the `prometheus` service**: `profiles: [monitoring]`, image pinned, command flags `--config.file=/etc/prometheus/prometheus.yml`, `--storage.tsdb.path=/prometheus`, `--storage.tsdb.retention.time=15d`; config mounted read-only; `prometheus-data:/prometheus`; port `127.0.0.1:9090:9090`; `depends_on: code-review-backend` (service_started); `restart: unless-stopped`. Header comment gets the `--profile monitoring` start/stop lines.
- [ ] **Step 5: Run the three checks.** Expected: promtool "SUCCESS", config quiet exit 0, service list unchanged.
- [ ] **Step 6: Commit** `feat: Prometheus in a monitoring compose profile`.

### Task 2: Grafana with provisioned data source and dashboard

**Files:**
- Create: `monitoring/grafana/provisioning/datasources/prometheus.yml`
- Create: `monitoring/grafana/provisioning/dashboards/dashboards.yml`
- Create: `monitoring/grafana/dashboards/code-review-service.json`
- Modify: `compose.yaml` (new `grafana` service, `grafana-data` volume)
- Modify: `.github/workflows/ci.yml` (add a JSON check to the `monitoring` job)

**Interfaces:**
- Consumes: `http://prometheus:9090` (Task 1).
- Produces: data source uid `prometheus`; dashboard uid `code-review-service`, title "Code review service".

- [ ] **Step 1: Add the failing check**: `python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert d['uid']=='code-review-service' and len(d['panels'])>=8" monitoring/grafana/dashboards/code-review-service.json`. Run it. Expected: fails, file missing.
- [ ] **Step 2: Data source file**: one Prometheus data source, `uid: prometheus`, `url: http://prometheus:9090`, `isDefault: true`, `editable: false`.
- [ ] **Step 3: Dashboard provider file**: provider reading `/var/lib/grafana/dashboards`, `allowUiUpdates: false`.
- [ ] **Step 4: Dashboard JSON**, refresh 30s, time range last 1h, panels (all on data source uid `prometheus`):
  1. Reviews per minute by outcome — `sum by (outcome) (rate(reviews_total[5m])) * 60`
  2. Review time p50 / p95 — `histogram_quantile(0.5|0.95, sum by (le) (rate(review_duration_seconds_bucket[5m])))`
  3. p95 time per analyzer — `histogram_quantile(0.95, sum by (le, analyzer) (rate(analyzer_duration_seconds_bucket[5m])))`
  4. Analyzer failures by reason — `sum by (analyzer, reason) (increase(analyzer_failures_total[1h]))`
  5. Findings by severity — `sum by (severity) (increase(findings_total[1h]))`
  6. Findings by source — `sum by (source) (increase(findings_total[1h]))`
  7. HTTP requests by route and status — `sum by (route, status) (rate(http_requests_total[5m]))`, plus `rate(rate_limited_total[5m])`
  8. Memory and event-loop lag — `process_resident_memory_bytes`, `nodejs_eventloop_lag_seconds`
  9. Service up — `up{job="code-review-backend"}` (stat)
- [ ] **Step 5: Add the `grafana` service**: `profiles: [monitoring]`, image pinned, env `GF_AUTH_ANONYMOUS_ENABLED=true`, `GF_AUTH_ANONYMOUS_ORG_ROLE=Viewer`, `GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH=/var/lib/grafana/dashboards/code-review-service.json`, `GF_ANALYTICS_REPORTING_ENABLED=false`; provisioning and dashboards mounted read-only; `grafana-data:/var/lib/grafana`; port `127.0.0.1:${GRAFANA_PORT:-3030}:3000`; `depends_on: prometheus`; `restart: unless-stopped`.
- [ ] **Step 6: Run the JSON check and `docker compose --profile monitoring config --quiet`.** Expected: both pass.
- [ ] **Step 7: Commit** `feat: Grafana with a provisioned code review dashboard`.

### Task 3: README and a live check

**Files:**
- Modify: `README.md` ("In containers": new "Monitoring" subsection after Backups)

- [ ] **Step 1: README subsection**: what it shows; start with `docker --context kiri compose --profile monitoring up -d`; open http://localhost:3030 (Grafana, no login to view) and http://localhost:9090 (Prometheus); stop with `--profile monitoring down`; panels move only while reviews run; data kept in two volumes.
- [ ] **Step 2: Live check** (in the real repo after copying, user starts the profile): Prometheus `/api/v1/targets` shows `code-review-backend` health `up`; Grafana `/api/health` ok; `/api/dashboards/uid/code-review-service` returns the dashboard anonymously; after one review in Lens, `reviews_total` has a sample; `docker compose port grafana 3000` shows `127.0.0.1`.
- [ ] **Step 3: Restart check**: `docker compose --profile monitoring restart grafana`; the dashboard is still there.
- [ ] **Step 4: Commit** `docs: monitoring profile in the README` (with the spec and this plan).
