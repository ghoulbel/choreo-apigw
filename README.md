# choreo-apigw — Self-hosted API-Management-Stack (Choreo / WSO2)

Ein API-Management-Stack, der **vollständig selbst gehostet** (self-hosted) wird — auf
Basis von [Choreo Labs / WSO2 API Platform](https://github.com/wso2/api-platform):
API Control Plane (ACP), API Portal, Gateway, Platform API und Keycloak als Identity
Provider. Betreibbar mit `docker compose`, ohne Cloud-Abhängigkeit.

> **Grundprinzip:** *So einfach wie möglich, so komplex wie nötig.* Die Produkte bleiben
> so **nativ** wie möglich; Anpassungen gibt es nur, wo sie für den self-hosted Betrieb
> nötig sind. Jede Änderung ist **pro Anwendung** dokumentiert → [`docs/changes/`](docs/changes/).

## Architektur

```
                         Browser (localhost)
                                │
        ┌───────────────────────┼───────────────────────────┐
        │                       │                           │
   ACP :8085              Portal :19543              Grafana :3001
        │                       │                           │
        └───────────────────────┼───────────────────────────┘
                                │ OIDC (Auth)
                        Keycloak-Proxy :18443  (nginx, Hostname-Umschreibung)
                                │
                          Keycloak :8443  ◄── IdP für ACP/Portal/Gateway
                                │
   ┌────────────────────────────┼────────────────────────────┐
   │                            │                            │
Platform API :9243  ◄── WebSocket ──►  Gateway-Controller    │
   │                            │              │             │
   │                      PostgreSQL      Gateway-Runtime :8443
   │                    (3 DBs)           (Datenebene, Policies)
   │                            │
   └── Publish-Push (SharedKey) ──► API Portal
```

**Zwei Keycloak-Adressen** (bewusst): ACP/Portal/Gateway erreichen Keycloak
**server-seitig** über `https://keycloak:8443` (internes Docker-Netzwerk), der
**Browser** aber über `https://localhost:18443` (nginx-Proxy, der die Adresse in
`Location`-Headern und JSON umschreibt).

## Komponenten

| Komponente | Image / Quelle | Port | Doku |
|------------|----------------|------|------|
| **API Control Plane (ACP)** | Quellcode-Build `forge-acp:1.0.0` | http://localhost:8085 | [01](docs/changes/01-api-control-plane.md) |
| **API Portal** | Quellcode-Build `forge-api-portal:1.0.0` | https://localhost:19543 | [02](docs/changes/02-api-portal.md) |
| **Gateway** (Controller + Runtime) | Custom-Build `…:1.2.0-otel` | https://localhost:8443 | [03](docs/changes/03-gateway.md) |
| **Platform API** | Image (Digest-Pin) | https://localhost:9243 | [04](docs/changes/04-platform-api.md) |
| **Keycloak** (IdP) | Image `keycloak:26.0` | http://localhost:18080 | [05](docs/changes/05-keycloak.md) |
| **Observability** | Prometheus / Grafana / Loki | :9095 / :3001 / :3100 | [06](docs/changes/06-observability.md) |
| **Eigene Policies** | Go-Quellcode | — | [07](docs/changes/07-custom-policies.md) |
| **PostgreSQL** | Image `postgres:16` | intern | — |

Eine Übersicht aller Änderungen (nativ vs. angepasst) gibt
[`docs/changes/00-overview.md`](docs/changes/00-overview.md).

## Schnellstart

### Voraussetzung

- Docker + Docker Compose (v2)
- Die **eigenen Images** müssen gebaut oder geladen sein (ACP, Portal, Gateway —
  nicht in einer Registry veröffentlicht). → [`images/README.md`](images/README.md)
- Für den ACP-Quellcode-Build optional: ein Clone von `wso2/api-platform` in `stack/src/`.

### Installation

```bash
cd stack

# 1. Einmalige Einrichtung: erzeugt .env + secrets.env mit zufälligen Secrets
./scripts/setup.sh

# 2. Stack starten (wartet auf Health-Endpoints)
./scripts/start.sh
```

`setup.sh` generiert alle Zugangsdaten (PostgreSQL, Portal, Grafana, Admin, Keycloak)
und den Portal-Shared-Key. `start.sh` startet den Stack, richtet Zertifikate +
CA-Bundle zur Laufzeit ein (kein eingechecktes Zertifikat) und führt abschliessend
`bootstrap.sh` aus: die Organisation «default» und das Gateway «forge-gateway» werden
automatisch registriert und der Gateway-Token in `secrets.env` geschrieben — der Stack
ist damit ohne manuelle Schritte turnkey nutzbar.

### Zugriff

| Dienst | URL | Anmeldung |
|--------|-----|-----------|
| **ACP** | http://localhost:8085 | `admin` / `$FORGE_ADMIN_PASSWORD` (via Keycloak-Login) |
| **API Portal** | https://localhost:19543 | Demo-Nutzer (self-signed-Zertifikat annehmen) |
| **Keycloak Admin** | http://localhost:18080/admin/master/console/ | `admin` / `$KEYCLOAK_ADMIN_PASSWORD` |
| **Grafana** | http://localhost:3001 | `admin` / `$FORGE_GRAFANA_ADMIN_PASSWORD` oder Keycloak |
| **Platform API** | https://localhost:9243 | — |
| **Gateway** | https://localhost:8443 | — |

**Demo-Nutzer** (Keycloak-Realm `forge`): `admin` / `forge-admin-2026`,
`developer` / `forge-dev-2026`, `consumer` / `forge-consumer-2026`.
*(Nur für Demos — für ernsthafte Nutzung ändern.)*

### Stoppen

```bash
cd stack
./scripts/stop.sh        # Container stoppen, Volumes (Daten) bleiben erhalten
```

## Dokumentation

| Dokument | Inhalt |
|----------|--------|
| [`docs/architecture.md`](docs/architecture.md) | Komponenten, Netzwerk, Ports, Abläufe im Detail |
| [`docs/setup.md`](docs/setup.md) | Schritt-für-Schritt-Installation (inkl. Image-Builds) |
| [`docs/operations.md`](docs/operations.md) | Betrieb, Gateway-Anbindung, Fehlerbehebung, Wiederherstellung |
| [`docs/changes/`](docs/changes/) | **Pro Anwendung:** was geändert wurde und wie |
| [`images/README.md`](images/README.md) | Image-Inventar + Build-/Load-Anleitung |
| [`patches/`](patches/) | Patches für Quellcode-Builds (ACP-Dockerfile) |

## Lizenz

Basierend auf [WSO2 API Platform](https://github.com/wso2/api-platform) (Apache License 2.0).
Die SQL-Init-Skripte tragen den ursprünglichen WSO2-Lizenzkopf. Eigene Ergänzungen in
diesem Repo stehen unter der gleichen Lizenz, sofern nicht anders angegeben.