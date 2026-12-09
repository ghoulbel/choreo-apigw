# 06 — Observability (Prometheus, Grafana, Loki)

**Quelle:** Veröffentlichte Images (`prom/prometheus`, `grafana/grafana`, `grafana/loki:3.5.0`)
**Status:** 🟨konfiguriert (Provisioning, Dashboards, OAuth)
**Ports:** Prometheus `http://localhost:9095`, Grafana `http://localhost:3001`, Loki `http://localhost:3100`

## Änderungen

### 1. Prometheus (`stack/observability/prometheus/prometheus.yml`)

Scrapt die Metrics-Endpunkte des Stacks:

- Gateway-Controller-Metrics (`gateway-controller:9091`, Host-Port `9011`),
- Gateway-Runtime / Policy-Engine-Metrics (`:9003`),
- Platform-API- und eigene Endpunkte.

### 2. Loki (`stack/observability/loki/config.yaml`)

Loki nimmt **OTLP-Logs** vom Gateway-Receiver auf (`-target=all`, OTLP auf `:3100`).
Das Gateway publiziert Analytics direkt an `http://loki:3100/otlp/v1/logs`
(→ [03-gateway.md](03-gateway.md)). Ein separater OTel-Collector ist **nicht** nötig.

### 3. Grafana (`stack/observability/grafana/`)

- **Provisioning:** Datasources (`prometheus.yml`, `loki.yml`) und Dashboards werden
  automatisch eingerichtet (`provisioning/datasources/`, `provisioning/dashboards/`).
- **Dashboards:** `api-analytics`, `consumer-analytics`, `gateway-controller`,
  `infrastructure-overview`, `policy-engine` (JSON unter `grafana/dashboards/`).
- **OAuth via Keycloak:** Grafana nutzt den generischen OAuth (`generic_oauth`) mit dem
  Keycloak-Client `acp-console` und dem Redirect `http://localhost:3001/login/generic_oauth`.
  Damit meldet man sich mit denselben Keycloak-Nutzern an.
- **Admin-Passwort:** `$FORGE_GRAFANA_ADMIN_PASSWORD` (aus `.env`).

> **Hinweis Portal-Link:** Der ACP-Insights-Link zeigt auf Grafana
> (`VITE_MOESIF_WEB_URL=http://localhost:3001`, → [01-api-control-plane.md](01-api-control-plane.md)).

## Zugriff

| Dienst | URL | Anmeldung |
|--------|-----|-----------|
| Grafana | http://localhost:3001 | `admin` / `$FORGE_GRAFANA_ADMIN_PASSWORD` oder Keycloak-Login |
| Prometheus | http://localhost:9095 | — |
| Loki | http://localhost:3100 | — |