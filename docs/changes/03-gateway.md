# 03 — Gateway (Controller + Runtime)

**Quelle:** Custom-Build `forge-gateway-gateway-{controller,runtime}:1.2.0-otel`
**Status:** 🟥angepasst (eigenes Image mit Policy-Katalog + OTel)
**Ports:** Runtime `https://localhost:8443` (HTTP `8380`), Controller-Admin `9094`, Metrics `9011`

## Aufbau

Der Gateway besteht aus zwei Diensten (aus `wso2/api-platform`):

- **gateway-controller** — verwaltet Konfiguration, Policies und verbindet sich per
  WebSocket mit der Platform API (Control Plane).
- **gateway-runtime** — die eigentliche Datenebene (Envoy-basiert), führt die Policies aus.

Beide teilen `stack/config/gateway-config.toml`.

## Änderungen

### 1. Eigenes Image mit Policy-Katalog (`1.2.0-otel`)

Das laufende Image ist ein **Custom-Build** mit **65 Policies** (Upstream-Katalog) und
OTel-Analytics. Der Policy-Katalog ist in `gateway/build.yaml` dokumentiert — er ist
**identisch** mit dem Upstream-Katalog aus `wso2/api-platform` (`gateway/build.yaml`,
Zweig `main`). Das Image wurde mit der nativen Toolchain gebaut:

```bash
ap gateway image build --name forge-gateway   # benötigt Docker + gateway/build.yaml
```

**Versionshinweis:** Das laufende Image trägt das Tag `1.2.0-otel`. Ein frischer Build
aus `gateway/build.yaml` (`gateway.version: 1.2.1`) erzeugt ein Image mit dem
entsprechenden Upstream-Versionstag. Die Policy-Liste ist identisch; nur das Versionsetikett
unterscheidet sich. Siehe `images/README.md` für Details zum Taggen.

**Fallback:** Es gibt zusätzlich die veröffentlichten Upstream-Images
`ghcr.io/wso2/api-platform/gateway-controller:1.2.0` und `…gateway-runtime:1.2.0`
(54 Policies, vollständiger Upstream-Katalog). Diese können als Ersatz verwendet werden,
enthalten aber nicht die zusätzlichen im `1.2.0-otel`-Build enthaltenen Policies.

### 2. OTel-Analytics → Loki (Moesif deaktiviert)

In `gateway-config.toml`:

```toml
[analytics]
enabled = true
enabled_publishers = ["otel"]

[analytics.publishers.otel]
endpoint = "http://loki:3100/otlp/v1/logs"
service_name = "forge-gateway"
```

Gateway-Analytics werden direkt an **Loki** (OTLP) gesendet — kein separater
OTel-Collector nötig.

**Moesif wurde entfernt** (Upstream-Default: `enabled_publishers = ["moesif", "otel"]`).
Moesif ist ein externes Analytics-SaaS, das eine bezahlte Application ID erfordert und zu
`eu.api.moesif.net` phone-home'd. Entscheidender: Die Config verweist auf die
**pflichtige** Env-Variable `APIP_GW_ANALYTICS_PUBLISHERS_MOESIF_APPLICATION_ID` ohne
Default — da `setup.sh` sie nicht erzeugt, **crasht** Controller und Runtime beim Start
(`config interpolation failed … required env var … is not found`). Weil das Gateway
**alle** `{{ env }}`-Tokens der Datei beim Start interpoliert, muss der komplette
Moesif-Block entfernt werden (nicht nur deaktiviert). Die Analytics übernimmt die
otel→Loki-Pipeline.

### 3. Control-Plane-Verbindung

```toml
[controller.controlplane]
host = "platform-api:9243"          # der Controller ergänzt wss://
token = '{{ env "APIP_GW_CONTROLLER_CONTROLPLANE_TOKEN" "" }}'
gateway_name = "forge-gateway"
insecure_skip_verify = true
```

Der **Registrierungs-Token** liegt in `secrets.env`
(`APIP_GW_CONTROLLER_CONTROLPLANE_TOKEN`). Er wird **nicht** eingecheckt.

> **Wichtig:** Der Token wird über die Platform-API erzeugt
> (`POST /api/v0.9/gateways/forge-gateway/tokens`, max. 2 aktive Tokens). Gehört die
> Platform-API-Datenbank (z. B. durch eine schema-only-Wiederherstellung) Daten verloren,
> ist der alte Token ungültig (HTTP 401). Dann: Gateway neu registrieren, neuen Token
> erzeugen, `secrets.env` aktualisieren, Controller neu erstellen. Siehe `operations.md`.

### 4. JWT-Auth-Keymanager (Policy `jwtauth_v1`)

```toml
[controller.policy_configurations.jwtauth_v1.keymanagers.DemoIssuer]
# Inline-Public-Key für die UC2-Demo

[controller.policy_configurations.jwtauth_v1.keymanagers.Keycloak]
issuer = "https://keycloak:8443/realms/forge"
jwks_url = "https://keycloak:8443/realms/forge/protocol/openid-connect/certs"
```

Zwei Keymanager: `DemoIssuer` (statischer Schlüssel für die Demo) und `Keycloak`
(dynamische JWKS vom Realm `forge`) — damit können Keycloak-signierte Tokens validiert werden.

### 5. Basis-Auth für den Controller

```toml
[controller.auth.basic]
admin = { username = "...", password_hash = "..." }
```

Der Bcrypt-Hash kommt aus `secrets.env`
(`APIP_GW_CONTROLLER_AUTH_BASIC_ADMIN_PASSWORD_HASH`), erzeugt von `setup.sh`.

### 6. Mehrere Umgebungen — gw-dev / gw-ref / gw-prod

Für den gestaffelten Rollout (Dev → Ref → Prod) laufen **drei** Gateway-Paare
(Controller + Runtime) parallel, jedes mit eigener Identität, eigenem Token und eigenem
Daten-Volume:

| Umgebung | Services | HTTPS (Host) | `properties.environment` |
|----------|----------|--------------|--------------------------|
| Dev | `gateway-controller` / `gateway-runtime` | `8443` | `development` |
| Ref | `gateway-controller-ref` / `gateway-runtime-ref` | `8444` | `reference` |
| Prod | `gateway-controller-prod` / `gateway-runtime-prod` | `8445` | `production` |

Die Zertifikate (Listener, Public-Certs, AES-GCM) sind **gemeinsam** genutzt; jede
Umgebung hat nur ihr eigenes `forge-gateway-data*`-Volume. Die Controller-Identität kommt
aus Env-Overrides (`APIP_GW_CONTROLLER_SERVER_GATEWAY_ID`, `…_GATEWAY_NAME`,
`…_CONTROLPLANE_TOKEN = ${GW_DEV_TOKEN:-}` / `${GW_REF_TOKEN:-}` / `${GW_PROD_TOKEN:-}`),
die `setup-envs.sh` in die `.env` schreibt.

`stack/scripts/setup-envs.sh` registriert die drei Gateways idempotent bei der Platform API
(`POST /api/v0.9/gateways` mit `properties.environment`), erzeugt je ein Registrierungs-Token
(`POST …/gateways/<id>/tokens`) und schreibt `GW_DEV_TOKEN`/`GW_REF_TOKEN`/`GW_PROD_TOKEN`
in die `.env`. Die Platform-API-Egress-Allowlist
(`config/platform-api-config.toml` → `gateway_relay.egress.allow_hosts`) enthält alle drei
In-Netz-Runtime-URLs (`https://gateway-runtime{, -ref,-prod}:8443`).

> **Wichtig — `properties.gatewayMode`:** Das ACP leitet «self-hosted» vs. «cloud gateway»
> **ausschliesslich** aus dem freiform-Property `properties.gatewayMode` ab
> (`ACP gatewayDisplay.ts`: fehlt/unbekannt ⇒ `managed` ⇒ Chip «cloud gateway»). Die
> Registrierung setzt deshalb `"gatewayMode":"self-hosted"` (plus `"version":"1.0"`) — sonst
> zeigt die Gateway-Liste fälschlich «cloud gw». `setup-envs.sh` ergänzt das Tag auch bei
> **bereits registrierten** Gateways idempotent per `GET`→merge→`PUT /api/v0.9/gateways/<id>`
> (Deployments bleiben dabei unberührt).

**Rollout-Ablauf (manuell, ohne Code):** API auf der ACP-**Deploy**-Seite zuerst auf
`gw-dev` deployen, testen, dann auf `gw-ref` und schliesslich auf `gw-prod` deployen.
Automatische «Promotion» ist eine Choreo-Cloud-Pipeline-Funktion und im OSS-ACP nicht
enthalten (→ `issue.md`).

## Eigene Policies

Die drei eigenen SOAP-Policies (`soap-to-xml`, `xml-to-soap`, `transform-payload-case`)
sind **nicht** im `1.2.0-otel`-Image enthalten. Sie liegen unter `gateway/policies/` und
werden bei einem neuen Build über `filePath:` in `build.yaml` eingebunden.
→ [07-custom-policies.md](07-custom-policies.md)