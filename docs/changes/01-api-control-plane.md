# 01 — API Control Plane (ACP)

**Quelle:** `portals/api-control-plane` aus `github.com/wso2/api-platform` (Zweig `main`)
**Status:** 🟥angepasst (Quellcode-Build + Dockerfile-Patch)
**Image:** `forge-acp:1.0.0` · **Port:** `http://localhost:8085` (intern `8082`)

## Warum ein eigener Build?

Für die API Control Plane existiert **kein veröffentlichtes Image**. Sie muss aus dem
Quellcode gebaut werden. Der Build erfolgt über den `build:`-Abschnitt in
`stack/docker-compose.yaml`.

## Änderungen

### 1. Dockerfile-Patch (`patches/acp-dockerfile.patch`)

Der Original-Dockerfile führt `apk upgrade` und `apk add curl ca-certificates` aus. Das ist
in Umgebungen ohne zuverlässigen Zugriff auf die Alpine-CDN fehleranfällig. Der Patch:

- entfernt `apk upgrade` / `apk add curl ca-certificates` (das BFF-Binary ist statisch,
  `CGO_ENABLED=0`, und der Healthcheck braucht nur das in Alpine enthaltene `busybox wget`);
- ändert den Healthcheck von `curl -f` auf `wget -q -O /dev/null`.

Anwenden beim Build:

```bash
cd src/api-platform
git apply ../../patches/acp-dockerfile.patch   # oder: patch -p1 < ../../patches/acp-dockerfile.patch
```

### 2. Build-Argument `VITE_MOESIF_WEB_URL`

```yaml
args:
  VITE_MOESIF_WEB_URL: http://localhost:3001
```

Der ACP-Insights-Link wird auf das lokale Grafana (Port 3001) gerichtet statt auf einen
Cloud-Endpunkt.

### 3. Konfiguration über Env-Variablen (kein Code)

Alle Verhaltensanpassungen laufen über `APIP_ACP_*`-Umgebungsvariablen im
`api-control-plane`-Service (siehe `stack/docker-compose.yaml`):

| Variable | Wert | Zweck |
|----------|------|-------|
| `APIP_ACP_CONTROL_PLANE_URL` | `https://platform-api:9243` | Verbindung zur Platform API |
| `APIP_ACP_CONTROL_PLANE_TLS_SKIP_VERIFY` | `true` | Self-signed-Zertifikat der Platform API akzeptieren |
| `APIP_ACP_AUTH_MODE` / `_OIDC_ENABLED` | `oidc` / `true` | OIDC-Anmeldung via Keycloak |
| `APIP_ACP_AUTH_OIDC_DISCOVERY` | `false` | Discovery deaktiviert, Endpunkte explizit |
| `APIP_ACP_AUTH_OIDC_AUTHORITY` / `_ISSUER` | `https://keycloak:8443/realms/forge` | Server-seitig (Docker-Netzwerk) |
| `..._AUTHORIZATION_ENDPOINT` / `_END_SESSION_ENDPOINT` | `https://localhost:18443/...` | Browser-seitig (über nginx-Proxy) |
| `..._TOKEN_ENDPOINT` / `_JWKS_URI` | `https://keycloak:8443/...` | Server-seitig |
| `APIP_ACP_AUTH_OIDC_CLIENT_ID` / `_SECRET` | `acp-console` / `forge-acp-secret-…` | OIDC-Client |
| `APIP_ACP_AUTH_OIDC_REDIRECT_URL` | `http://localhost:8085/api/auth/callback` | Redirect nach Login |
| `APIP_ACP_AUTH_CLAIM_MAPPINGS_*` | `preferred_username`, `email`, `realm_access.roles`, `scope`, `organization` | Claim-Zuordnung |
| `APIP_ACP_AUTH_AUTHORIZATION_MODE` | `role` | Autorisierung per Rolle |
| `APIP_ACP_SESSION_COOKIE_SECURE` | `false` | Session-Cookie über HTTP (localhost) |
| `APIP_ACP_API_PORTAL_PUBLIC_URL` | `https://localhost:19543` | Browser-Link zum API Portal |

**Wichtiger Designpunkt — zwei Keycloak-Endpunkte:** Der ACP spricht Keycloak
server-seitig über `https://keycloak:8443` (internes Docker-Netzwerk) an, aber
Autorisierungs- und Logout-Endpunkte laufen **browser-seitig** über
`https://localhost:18443` (den nginx-Keycloak-Proxy). Deshalb ist
`OIDC_DISCOVERY=false` und jeder Endpunkt einzeln gesetzt.

### 4. Konfigurationsdatei

`stack/config/acp-config.toml` wird nach `/etc/api-control-plane/config.toml` gemountet.
Sie enthält u. a. `disable_features`, die Gateway-Versionen (`2026.09.24` STS sowie
`1.1`/`1.0`/`event` LTS) und den Verweis auf die Rollen→Scopes-Zuordnung.

## Build ausführen

```bash
# 1. Quellcode besorgen (einmalig)
git clone --depth 1 https://github.com/wso2/api-platform src/api-platform
# 2. Patch anwenden
cd src/api-platform && git apply ../../patches/acp-dockerfile.patch && cd ../..
# 3. Image bauen (aus stack/)
cd stack && docker compose build api-control-plane
```

Ohne Quellcode wird das vorhandene `forge-acp:1.0.0` verwendet (falls vorhanden).