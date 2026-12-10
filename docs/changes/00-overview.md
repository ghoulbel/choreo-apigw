# Änderungen im Überblick — nativ vs. angepasst

Dieses Verzeichnis dokumentiert **pro Anwendung**, was am originalen Choreo-/WSO2-Stack
(`github.com/wso2/api-platform`) verändert, ergänzt oder modifiziert wurde — und **wie**.

Grundprinzip: **So einfach wie möglich, so komplex wie nötig.** Die Produkte bleiben
so nativ wie möglich; Anpassungen nur, wo sie für den self-hosted Betrieb nötig sind.

## Legende

| Symbol | Bedeutung |
|--------|-----------|
| 🟦 **nativ** | Originalprodukt unverändert übernommen (Image oder Quellcode) |
| 🟨 **konfiguriert** | Nur Konfiguration/Env/Build-Argumente gesetzt, keine Code-Änderung |
| 🟥 **angepasst** | Quellcode-, Image- oder Setup-Änderung nötig |

## Komponenten-Matrix

| Komponente | Quelle | Status | Änderungen (Kurzform) |
|------------|--------|--------|------------------------|
| **API Control Plane (ACP)** | Quellcode-Build `portals/api-control-plane` | 🟥 | Dockerfile-Patch (kein `apk`, `wget`-Healthcheck), Build-Arg `VITE_MOESIF_WEB_URL`, OIDC-Env. → [01](01-api-control-plane.md) |
| **API Portal** | Quellcode-Build `portals/api-portal` (Zweig `main`) | 🟨 | Build aus `main` (Shared-Key-Auth), Port-Mapping `19543`, CA-Bundle, OIDC + Shared-Key. → [02](02-api-portal.md) |
| **Gateway (Controller + Runtime)** | Custom-Build `1.2.0-otel` | 🟥 | Eigenes Image mit 65 Policies + OTel-Analytics; `build.yaml`-Katalog. → [03](03-gateway.md) |
| **Platform API** | Veröffentlichtes Image (Digest-Pin) | 🟨 | OIDC-Auth (Keycloak), vorab provisioniertes Schema (Init-SQL), Rollen→Scopes, Shared-Key, Gateway-Relay-Allowlist. → [04](04-platform-api.md) |
| **Keycloak (IdP)** | Veröffentlichtes Image `keycloak:26.0` | 🟨 | Realm `forge` (Clients, Nutzer, Rollen, Mapper), Hostname-Config, nginx-Proxy. → [05](05-keycloak.md) |
| **Observability** | Veröffentlichte Images (Prometheus, Grafana, Loki) | 🟨 | Provisioning, Dashboards, Grafana-OAuth, OTel→Loki. → [06](06-observability.md) |
| **Eigene Policies (SOAP)** | Quellcode (Go) | 🟥 | 3 eigene Policies, nicht im Gateway-Image. → [07](07-custom-policies.md) |
| **PostgreSQL** | Veröffentlichtes Image `postgres:16` | 🟦 | Init-Skripte für die drei Datenbanken. |
| **nginx (Keycloak-Proxy)** | Veröffentlichtes Image `nginx:alpine` | 🟨 | Hostname-Umschreibung `keycloak:8443` → `localhost:18443`. |

## Was bewusst NICHT geändert wurde

- **Keine Patches an der Platform-API, am Gateway oder am Portal-Quellcode.** Alle
  Anpassungen laufen über Konfiguration, Env-Variablen, Build-Argumente oder separate
  Images — die Produkte bleiben ohne Weiteres aktualisierbar.
- **Keine Cloud-Abhängigkeiten.** Policy Hub, Insights und Moesif werden über Env/Build-Args
  auf lokale bzw. eigene Endpunkte gerichtet oder deaktiviert.
- **Original-Lizenzien bleiben erhalten.** Die SQL-Init-Skripte tragen den WSO2-Apache-2.0-Header.

## Dateisystem-Überblick

```
choreo-apigw/
├── README.md                  Quereinstieg, Architektur, Schnellstart
├── docs/
│   ├── architecture.md        Komponenten, Netzwerk, Ports, Ablauf
│   ├── setup.md               Schritt-für-Schritt-Installation
│   ├── operations.md          Betrieb, Gateway-Anbindung, Fehlersuche
│   └── changes/               ← dieses Verzeichnis (pro Anwendung)
├── stack/                     Docker-Compose-Stack (lauffähig)
│   ├── docker-compose.yaml
│   ├── .env.example           Vorlage (setup.sh generiert echte Werte)
│   ├── config/                Alle Konfigurationsdateien
│   ├── db/                    PostgreSQL-Init-Skripte
│   ├── scripts/               setup/start/stop/health + Zertifikats-Init
│   └── observability/         Prometheus, Loki, Grafana
├── gateway/
│   ├── build.yaml             Policy-Katalog (65 Policies) für Gateway-Build
│   └── policies/              3 eigene SOAP-Policies (Go-Quellcode)
├── patches/
│   └── acp-dockerfile.patch   Dockerfile-Patch für den ACP-Quellcode-Build
└── images/
    └── README.md              Image-Inventar + Build-/Load-Anleitung
```