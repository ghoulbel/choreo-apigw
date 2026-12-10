# 04 — Platform API

**Quelle:** Veröffentlichtes Image `ghcr.io/wso2/api-platform/platform-api` (Digest-Pin)
**Status:** 🟨konfiguriert (kein Code-Änderung)
**Image:** `ghcr.io/wso2/api-platform/platform-api@sha256:294164e3…` · **Port:** `https://localhost:9243`

Die Platform API ist das **Control Plane** des Stacks: sie verwaltet Organisationen,
Nutzer, Gateways, APIs und Policies und verbindet ACP, Portal und Gateway.

## Änderungen

### 1. Digest-Pin statt `latest`

Im Compose ist das Image auf einen konkreten **Digest** gepinnt (reproduzierbar), nicht
auf `latest`:

```yaml
image: ghcr.io/wso2/api-platform/platform-api@sha256:294164e304196fed03e95aff80c7464449a6ed74b15204bb658f60c4ff5f1d88
```

### 2. Schema wird vorab bereitgestellt — *nicht* automatisch

Die Platform API **legt das Postgres-Schema nicht selbst an.** Schema-DDL wird im Produkt
nur für **SQLite** ausgeführt (lokale Demo-Deployments); für alle Server-Datenbanken muss
das Schema **vom Betreiber vorab** bereitgestellt werden — automatisches DDL gegen eine
externe Datenbank ist ein bewusstes Sicherheitsrisiko. Das im Compose gesetzte
`APIP_CP_DATABASE_EXECUTE_SCHEMA_DDL=true` wird für Postgres daher **ignoriert**
(Logzeile: `Skipping schema DDL execution — schema must be pre-provisioned`).

Das Repo provisioniert das Schema deshalb vollständig über das PostgreSQL-Init-Script
`stack/db/02-init-platform-api.sql`: es legt die Datenbank `platform_api` an und spielt
das kanonische Upstream-Schema ein
(`platform-api/internal/database/schema.postgres.sql`, 48 Tabellen — u. a. `organizations`,
`events`, `gateways`, `user_idp_references`). Das Script läuft beim **ersten** Start von
Postgres (leeres Datenverzeichnis) über `docker-entrypoint-initdb.d` — analog zum
Portal-Schema in `01-init-api-portal.sql`.

> **Symptom bei fehlendem Schema:** `platform-api` startet nicht und fährt wieder herunter
> (`Restarting`), mit `relation "organizations" does not exist` bzw.
> `relation "events" does not exist` (SQLSTATE 42P01). Abhilfe:
> `docker compose down -v` (das Postgres-Volumen löschen) und neu starten, damit das
> Init-Script erneut läuft.

### 3. OIDC-Authentifizierung via Keycloak

```toml
[platform_api.auth]
mode = "idp"

[platform_api.auth.idp]
name = "keycloak"
issuer = "https://keycloak:8443/realms/forge"
jwks_url = "https://keycloak:8443/realms/forge/protocol/openid-connect/certs"
token_url = "https://keycloak:8443/realms/forge/protocol/openid-connect/token"
authorization_url = "https://localhost:18443/realms/forge/protocol/openid-connect/auth"
client_id = "acp-console"
```

Die Platform API validiert die Keycloak-JWTs (JWKS) und ordnet Nutzern Rollen zu.
**Wichtig:** Der **Issuer** muss mit dem `iss`-Claim im Token übereinstimmen
(`https://keycloak:8443/realms/forge`), die `authorization_url` ist jedoch browser-seitig
(`localhost:18443`, nginx-Proxy).

### 4. Rollen→Scopes-Zuordnung

`stack/config/role-to-scope-mapping.yaml` → `/etc/platform-api/role-to-scope-mapping.yaml`.
Sie bildet Keycloak-Rollen auf Platform-API-Scopes ab (`ap:*` für Platform API/ACP).
**Achtung:** Die Scopes müssen zu den im Image verfügbaren Scopes passen (z. B. 117 Scopes
in `0.16.0`, 125 in `main`).

### 5. Shared-Key für Portal-Pushes

Die Platform API pusht veröffentlichte APIs an das API Portal
(`APIP_CP_DEFAULT_API_PORTAL_API_URL: https://api-portal:9543`) und authentifiziert sich
dabei mit `Authorization: SharedKey <roh>`. Der rohe Key wird **verschlüsselt in der
Tabelle `api_portals`** gespeichert (bei der Portal-Registrierung hinterlegt). Das Portal
vergleicht den SHA-256-Hash. → [02-api-portal.md](02-api-portal.md)

### 6. TLS-Client

```toml
[platform_api.http_client.tls]
root_ca_file = "/etc/platform-api/portal-ca/cert.pem"
insecure_skip_verify = true
```

Self-signed-Zertifikate werden akzeptiert (`insecure_skip_verify = true`).

### 7. Gateway-Relay (Test-Konsole → Gateway)

Die **Test-/Try-It-Konsole** im ACP ruft eine API nicht direkt am Gateway auf, sondern über
die Platform API (`POST /api/v0.9/gateway-relay/invoke`). Die Platform API prüft dabei eine
**Egress-Allowlist** (`gateway_relay.egress.allow_hosts`); ein Ziel, das auf keinen Eintrag
passt, wird mit **403** `REST_API_INVOKE_TARGET_NOT_ALLOWED` abgewiesen. Die ACP-UI zeigt
dafür «The portal is not configured to reach this gateway. Ask an administrator to allow
it.» — der Fehler sitzt also **nicht** am Portal, sondern in der Platform API.

**Der Upstream-Default ist nur `https://localhost:8443`.** `bootstrap.sh` registriert das
Gateway aber unter der In-Netzwerk-Adresse `https://gateway-runtime:8443` — die im Default
fehlt und daher jeden Test-Aufruf mit 403 blockiert. Deshalb:

```toml
[platform_api.gateway_relay]
tls_skip_verify = true

[platform_api.gateway_relay.egress]
allow_hosts = '{{ env "APIP_CP_GATEWAY_RELAY_EGRESS_ALLOW_HOSTS" "https://gateway-runtime:8443,https://localhost:8443" }}'
```

- `allow_hosts` enthält die registrierte Gateway-Adresse `https://gateway-runtime:8443`
  (kommagetrennt, `*`-Glob im Host erlaubt).
- `tls_skip_verify = true`, weil das Gateway ein **selbstsigniertes** Zertifikat nutzt —
  sonst folgt nach der Allowlist-Prüfung `REST_API_INVOKE_UPSTREAM_UNREACHABLE`.
  (`ca_file` und `tls_skip_verify` sind alternativ; hier nur Letzteres setzen.)

> **Änderung wirkt erst nach Neuerstellen:** `docker compose up -d --force-recreate platform-api`
> (die Config ist read-only gemountet).

## Zur Laufzeit erzeugte Zustände (nicht reproduzierbar aus dem Repo)

Folgende Daten werden **zur Laufzeit** erzeugt und sind **nicht** Teil des Repo:

- **Organisation** `default` (Tabelle `organizations`).
- **Gateway-Registrierung** + **Token** (`gateways`, `gateway_tokens`).
- **Nutzer-Zuordnungen** (`user_idp_references`, `user_organization_mappings`) —
  verknüpfen Keycloak-`sub` mit der Organisation.

Die ersten beiden legt **`stack/scripts/bootstrap.sh` automatisch und idempotent an**
(wird von `start.sh` aufgerufen): Es meldet sich als Admin an, erzeugt die Organisation
`default`, registriert das Gateway `forge-gateway` und schreibt dessen
Registrierungstoken nach `secrets.env`. Die **Nutzer-Zuordnungen** müssen nicht per Hand
angelegt werden — die Platform API «healt» sie beim ersten API-Aufruf automatisch aus den
Token-Claims `sub` + `organization` (siehe Hinweis unten). Damit ist ein frischer Stack
nach `start.sh` sofort turnkey nutzbar (ACP zeigt die Organisation, Gateway verbindet sich).

> **Hinweis `sub`-Claim:** Damit die Platform API Nutzer stabil identifizieren kann, muss
> das Access Token einen `sub`-Claim tragen. Dieser wird per Keycloak-Protocol-Mapper
> sichergestellt (→ [05-keycloak.md](05-keycloak.md)). Ohne `sub` vergibt die Platform API
> pro Request eine zufällige UUID, und die Organisations-Zuordnung geht verloren
> (Symptom in den Logs: „Failed to heal organization membership … violates foreign key
> constraint").