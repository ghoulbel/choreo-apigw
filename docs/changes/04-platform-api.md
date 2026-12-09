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

### 2. Automatisches Schema-DDL

```toml
[platform_api.database]
driver = "postgres"
host = "postgres"
name = "platform_api"
execute_schema_ddl = true
```

Beim Start wird das Datenbankschema **automatisch** angelegt
(`APIP_CP_DATABASE_EXECUTE_SCHEMA_DDL=true`). Für eine frische Installation ist deshalb
keine manuelle Schema-Einspielung nötig. (Ein Schema-Dump aus einer bestehenden
Installation wird nur zur **Wiederherstellung** einer defekten DB benötigt — siehe
`operations.md`.)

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

## Zur Laufzeit erzeugte Zustände (nicht reproduzierbar aus dem Repo)

Folgende Daten werden **zur Laufzeit** erzeugt und sind **nicht** Teil des Repo:

- **Organisation** `default` (Tabelle `organizations`).
- **Nutzer-Zuordnungen** (`user_idp_references`, `user_organization_mappings`) —
  verknüpfen Keycloak-`sub` mit der Organisation.
- **Gateway-Registrierung** + **Token** (`gateways`, `gateway_tokens`).

Diese werden über ACP/Platform-API angelegt oder (für die Demo) per Hand ins Spiel gebracht.
Siehe `operations.md` für den Ablauf und für den Fall, dass die Datenbank zurückgesetzt wurde.

> **Hinweis `sub`-Claim:** Damit die Platform API Nutzer stabil identifizieren kann, muss
> das Access Token einen `sub`-Claim tragen. Dieser wird per Keycloak-Protocol-Mapper
> sichergestellt (→ [05-keycloak.md](05-keycloak.md)). Ohne `sub` vergibt die Platform API
> pro Request eine zufällige UUID, und die Organisations-Zuordnung geht verloren
> (Symptom in den Logs: „Failed to heal organization membership … violates foreign key
> constraint").