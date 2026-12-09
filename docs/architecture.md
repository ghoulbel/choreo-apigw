# Architektur

Dieses Dokument beschreibt Komponenten, Netzwerk, Ports und die wichtigsten Abläufe im
Detail. Eine Übersicht aller Änderungen gibt [`changes/00-overview.md`](changes/00-overview.md).

## Komponenten im Überblick

| Komponente | Aufgabe | Image/Quelle |
|------------|---------|--------------|
| **PostgreSQL** | Persistenz für drei Datenbanken (`platform_api`, `api_portal`, `keycloak`) | `postgres:16` |
| **Keycloak** | Identity Provider: Anmeldung, Tokens (OIDC), JWKS, Rollen | `keycloak:26.0` |
| **keycloak-proxy** | nginx-Proxy, übersetzt Keycloak-Adressen browser-seitig | `nginx:alpine` |
| **Platform API** | Control Plane: Organisationen, Nutzer, Gateways, APIs, Policies | `platform-api` (Digest-Pin) |
| **API Portal** | Entwickler-Portal: API-Katalog, Selbstbedienung | `forge-api-portal:1.0.0` |
| **API Control Plane (ACP)** | Admin-Konsole für den Stack | `forge-acp:1.0.0` |
| **Gateway-Controller** | Gateway-Konfiguration/Policies, WebSocket zur Platform API | `…gateway-controller:1.2.0-otel` |
| **Gateway-Runtime** | Datenebene (Envoy), führt Policies aus | `…gateway-runtime:1.2.0-otel` |
| **Prometheus / Grafana / Loki** | Metriken, Dashboards, Logs | veröffentlicht |
| **certgen / portal-init** | Erzeugen Zertifikate + CA-Bundle zur Laufzeit | `alpine/openssl` |

## Netzwerk

Alle Dienste laufen in einem Docker-Bridge-Netzwerk `forge`. Die Kommunikation
innerhalb des Netzwerks nutzt Dienstnamen (`postgres`, `keycloak`, `platform-api`,
`api-portal`, `gateway-runtime` …).

**Zwei Pfade zu Keycloak** — das ist die zentrale architektonische Eigenheit:

| Pfad | Adresse | Wer | Warum |
|------|---------|-----|-------|
| **server-seitig** | `https://keycloak:8443` | Platform API, Portal, Gateway (JWKS), ACP (Token) | Direkt im Docker-Netzwerk, kein Proxy nötig. |
| **browser-seitig** | `https://localhost:18443` | Browser (Login/Logout/Discovery) | Der Browser kann `keycloak` nicht auflösen; der nginx-Proxy macht die Adresse via `sub_filter`/`proxy_redirect` in `Location`-Headern und JSON sichtbar. |

Weil die Adressen auseinanderlaufen, ist **OIDC-Discovery deaktiviert**
(`OIDC_DISCOVERY=false`) und jeder Endpunkt einzeln gesetzt (browser-seitig vs.
server-seitig).

## Ports (Host → Container)

| Dienst | Host-Port | Container-Port | Protokoll |
|--------|-----------|----------------|-----------|
| ACP | 8085 | 8082 | HTTP |
| API Portal | 9543, **19543** | 9543 | HTTPS |
| Platform API | 9243 | 9243 | HTTPS |
| Keycloak (Admin/HTTP) | 18080 | 8080 | HTTP |
| Keycloak-Proxy (HTTPS) | 18443 | 8443 | HTTPS |
| Gateway-Runtime (HTTPS) | 8443 | 8443 | HTTPS |
| Gateway-Runtime (HTTP) | 8380 | 8080 | HTTP |
| Gateway-Runtime (Admin) | 8381 | 8081 | HTTP |
| Gateway-Controller (Metrics) | 9011 | 9091 | HTTP |
| Gateway-Controller (Admin) | 9094 | 9092 | HTTP |
| Prometheus | 9095 | 9090 | HTTP |
| Grafana | 3001 | 3000 | HTTP |
| Loki | 3100 | 3100 | HTTP |

> **Portal `19543`:** Die OIDC-Callback-URL des Portals ist auf `localhost:19543`
> gesetzt; deshalb ist zusätzlich zu `9543` der Port `19543` gemappt.

## Zertifikate und Vertrauen

Alle TLS-Zertifikate sind **self-signed** und werden **zur Laufzeit** von
certgen-Containern erzeugt (nicht eingecheckt):

- `keycloak-certgen` → Volume `forge-keycloak-certs` (`CN=keycloak`)
- `platform-api-certgen` → Volume `forge-platform-api-certs` (`CN=platform-api`)
- `gateway-certgen` / `gateway-aesgcm` → Gateway-Zertifikate + AES-GCM-Schlüssel
- `portal-init` → Volume `forge-portal-tls` (Serve-Zertifikat `CN=api-portal`) und
  `forge-portal-ca` (Vertrauens-Bundle = Keycloak- + Platform-API-Zertifikat)

Das Portal setzt `NODE_EXTRA_CA_CERTS=/etc/api-portal/ca/bundle.pem`, um Keycloak und
Platform API zu vertrauen. Weil das Bundle **aus den liven Volumes** zusammengesetzt wird,
läuft es nie schief, wenn Zertifikate neu erzeugt werden.

→ Details: [`changes/02-api-portal.md`](changes/02-api-portal.md),
[`changes/05-keycloak.md`](changes/05-keycloak.md)

## Wichtige Abläufe

### Anmeldung (OIDC, z. B. ACP)

1. Browser → ACP (`localhost:8085`) → Weiterleitung zu
   `https://localhost:18443/realms/forge/protocol/openid-connect/auth` (Keycloak-Proxy).
2. Benutzer meldet sich an; Keycloak setzt Code und leitet zurück zum ACP-Callback
   (`http://localhost:8085/api/auth/callback`).
3. ACP tauscht server-seitig den Code gegen Tokens (`https://keycloak:8443/.../token`).
4. Das Access Token enthält u. a. `sub` (Nutzer-ID), `organization`, Rollen und Scopes
   (sichergestellt per Keycloak-Protocol-Mapper → [`changes/05`](changes/05-keycloak.md)).
5. ACP/Platform API validieren das Token gegen die JWKS und ordnen Rollen→Scopes zu.

### Gateway-Anbindung an die Platform API

1. In der ACP ein Gateway bereitstellen (`forge-gateway`).
2. Registrierungs-Token erzeugen (`POST /api/v0.9/gateways/forge-gateway/tokens`).
3. Token in `secrets.env` (`APIP_GW_CONTROLLER_CONTROLPLANE_TOKEN`) eintragen.
4. Gateway-Controller neu erstellen — er verbindet sich per WebSocket
   (`wss://platform-api:9243/...`) mit der Platform API.

→ Details: [`operations.md`](operations.md)

### Publish-Push (Platform API → Portal)

1. Eine API in der Platform API veröffentlichen.
2. Platform API pusst sie an das Portal (`https://api-portal:9543`) mit
   `Authorization: SharedKey <roh>`.
3. Das Portal hashet den empfangenen Schlüssel und vergleicht ihn mit
   `internal_auth.hash`; der Absender trägt die Rolle `platform-api-system`.

→ Details: [`changes/02-api-portal.md`](changes/02-api-portal.md),
[`changes/04-platform-api.md`](changes/04-platform-api.md)

### Observability

- **Metriken:** Prometheus scrapt Gateway-Controller-/Runtime-Endpunkte.
- **Logs:** Das Gateway publiziert OTel-Analytics direkt an Loki (OTLP, `:3100`).
- **Dashboards:** Grafana richtet Datasources + Dashboards automatisch ein;
  Anmeldung via Keycloak (generischer OAuth).

→ Details: [`changes/06-observability.md`](changes/06-observability.md)