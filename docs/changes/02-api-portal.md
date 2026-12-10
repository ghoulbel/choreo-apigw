# 02 — API Portal

**Quelle:** `portals/api-portal` aus `github.com/wso2/api-platform` (Zweig `main`)
**Status:** 🟨konfiguriert (Quellcode-Build aus `main`, kein Code-Patch)
**Image:** `forge-api-portal:1.0.0` · **Ports:** `https://localhost:19543` (und `9543`)

## Warum ein Build aus `main` statt des Release-Images?

Das veröffentlichte Release-Image `api-portal:1.0.0` enthält die **Shared-Key-Auth**
noch nicht. Diese wurde erst im Zweig `main` (Commit `2b022ca`, 2026-12-04) ergänzt und
wird für die Publish-Pushes der Platform API (`Authorization: SharedKey <raw>`) benötigt.
Deshalb wird das Portal aus `main` gebaut — **ohne** Code-Änderungen, nur aus dem aktuellen
Quellstand.

## Änderungen

### 1. Port-Mapping `19543:9543`

Die OIDC-Callback-URL des Portals ist auf `https://localhost:19543/...` konfiguriert.
Damit der Browser nach der Anmeldung korrekt zurückkehrt, ist zusätzlich zu `9543`
der Port `19543` auf den Container-Port `9543` abgebildet:

```yaml
ports:
  - 9543:9543
  - 19543:9543
```

### 2. TLS und CA-Bundle — `portal-init`-Container (neu)

Das Portal braucht zwei Zertifikat-Sets:

- **Eigenes Serve-Zertifikat** (HTTPS auf `:9543`/`:19543`, `CN=api-portal`).
- **Vertrauens-Bundle** für ausgehende TLS-Verbindungen (`NODE_EXTRA_CA_CERTS`), um
  Keycloak (Token-/JWKS-Endpunkt) und die Platform API zu vertrauen.

Beides wird **nicht eingecheckt**, sondern zur Laufzeit aus den liven Zertifikats-Volumes
erzeugt — sonst läuft ein eingechecktes Bundle bei einer Neuerzeugung der
Keycloak-/Platform-API-Zertifikate ins Leere (Symptom: HTTP 500 beim OIDC-Callback,
`InternalOAuthError: Failed to obtain access token`).

Der neue `portal-init`-Container (`stack/scripts/init-portal-certs.sh`) läuft nach
`keycloak-certgen` und `platform-api-certgen` und legt in die Volumes `forge-portal-tls`
und `forge-portal-ca`:

- `cert.pem`/`key.pem` — Serve-Zertifikat (idempotent, nur bei fehlender Datei);
- `bundle.pem` — `keycloak`- + `platform-api`-Zertifikat (bei jedem Lauf neu zusammengesetzt);
- `cert.pem` im CA-Volume — Kopie des Serve-Zertifikats (für `root_ca_file` der Platform API).

Das Portal bindet `forge-portal-tls` und `forge-portal-ca` ein; die Platform API bindet
`forge-portal-ca` ein.

**Dateiberechtigungen:** Der `portal-init`-Container läuft als root, das Portal-Image aber
als **UID 10001** (non-root). Das erzeugte `key.pem` wird deshalb per `chown` auf UID 10001
gelegt (und bei Mode `600` belassen) — sonst startet das Portal nicht mit
`EACCES: permission denied, open '/etc/api-portal/tls/key.pem'`. Das entspricht den übrigen
Zertifikats-Init-Skripten (`init-gateway-certs.sh`, `init-platform-api-certs.sh`,
`init-platform-api-jwt.sh`), die ebenfalls auf UID 10001 `chown`en.

### 3. OIDC-Konfiguration (Env)

| Variable | Wert |
|----------|------|
| `APIP_AP_AUTH_MODE` / `_IDP_NAME` | `idp` / `keycloak` |
| `APIP_AP_AUTH_IDP_ISSUER` | `https://keycloak:8443/realms/forge` |
| `APIP_AP_AUTH_IDP_AUTHORIZATION_URL` | `https://localhost:18443/...` (browser-seitig, Proxy) |
| `APIP_AP_AUTH_IDP_TOKEN_URL` / `_JWKS_URL` / `_USER_INFO_URL` | `https://keycloak:8443/...` (server-seitig) |
| `APIP_AP_AUTH_IDP_CLIENT_ID` / `_SECRET` | `api-portal` / `forge-portal-secret-…` |
| `APIP_AP_AUTH_IDP_CALLBACK_URL` | `https://localhost:19543/api-portal/default/callback` |
| `NODE_EXTRA_CA_CERTS` | `/etc/api-portal/ca/bundle.pem` |

### 4. Shared-Key / Internal-Auth

```yaml
APIP_AP_INTERNAL_AUTH_HASH: ${FORGE_PORTAL_INTERNAL_HASH}
```

Das Portal speichert nur den **SHA-256-Hash** des Shared Key. Die Platform API sendet bei
Publish-Pushes `Authorization: SharedKey <roh>`; das Portal hashet den empfangenen Wert
und vergleicht ihn. Der rohe Key (`FORGE_PORTAL_SHARED_KEY`) und sein Hash
(`FORGE_PORTAL_INTERNAL_HASH = sha256(raw)`) werden von `setup.sh` erzeugt und gehalten.
Der absenderseitige Principal trägt die Rolle `platform-api-system`.

### 5. Konfigurationsdatei + Rollen→Scopes

- `stack/config/devportal-config.toml` → `/app/configs/config.toml` (ersetzt das Image-Default;
  das Image-Default startet "fail closed" ohne Sicherheits-Secrets).
- `stack/config/portal-role-to-scope-mapping.yaml` → `/etc/api-portal/role-to-scope-mapping.yaml`.
  Sie gewährt der Rolle `platform-api-system` das `dp_admin`-Äquivalent
  (`[api_portal.auth.authorization]`-Sektion, **nicht** `[api_portal.authorization]`).

### 6. Portal-Registrierung — «Create portal» ist Cloud-only

Der Button **«Create portal»** in der ACP navigiert auf
`/organizations/<org>/managed-api-portals` (`src/routes/paths.ts:256`). Diese Route gehört
zum **Cloud-Plugin** und ist im self-hosted ACP-Build **nicht registriert**
(`src/routes/AppRoutes.tsx` kennt weder `managedApiPortals` noch `organizationPortals`).
Ergebnis: **«page not found»** — und ein frischer Stack kann über die UI **kein** Portal
anlegen («no portal is connected»).

Der self-hosted Weg ist die Platform-API selbst: `POST /api/v0.9/api-portals` mit
`{handle, name, url, sharedKey}`. `bootstrap.sh` erledigt das seit diesem Fix
**automatisch und idempotent** (Schritt 4): Es registriert `default-portal` unter
`https://api-portal:9543` mit dem rohen `FORGE_PORTAL_SHARED_KEY`. Damit zeigt die
ACP-Übersicht das Portal als verbunden, und Publish/Push funktioniert.

> Der `sharedKey` im Request muss dem Rohwert entsprechen, dessen SHA-256 das Portal als
> `APIP_AP_INTERNAL_AUTH_HASH` speichert (siehe §4). Beim Anlegen wird er verschlüsselt
> abgelegt und nie zurückgegeben.

### 7. Admin-Rolle & Einstellungen (Settings)

Das Portal blendet den **Settings**-Bereich nur für Administratoren ein (`sidebar.hbs`:
`{{#if profile.isAdmin}}`; `settingsRoute.js` verlangt `req.user.isAdmin`, sonst 403).
`isAdmin` wird aus den Rollen im Token abgeleitet.

**Problem:** Das Portal liest Rollen standardmässig aus dem **Top-Level-Claim `roles`**
(`auth.claim_mappings.roles`, Default `'roles'`). Keycloak legt Realm-Rollen jedoch unter
**`realm_access.roles`** ab. Folge: Das Portal sieht keine Rolle → `isAdmin=false` → der
`admin`-Nutzer (der die Realm-Rolle `admin` tatsächlich besitzt) sieht **keine Settings**.

**Fix:**

```toml
[api_portal.auth.claim_mappings]
roles = 'realm_access.roles'
```

Damit wird die Realm-Rolle `admin` erkannt; da `portal_roles.admin` (Default) ebenfalls
`admin` heisst, wird der Nutzer korrekt als Admin behandelt (`isAdmin=true`) und die
Settings erscheinen. Nach der Änderung das Portal neu erstellen
(`docker compose up -d --force-recreate api-portal`) und **neu anmelden**.

## Build ausführen

```bash
git clone --depth 1 https://github.com/wso2/api-platform src/api-platform
cd src/api-platform/portals/api-portal   # bzw. gemäss Build-Anleitung im Quellrepo
# Image als forge-api-portal:1.0.0 taggen
```

Details und Alternativen (docker save/load) in `images/README.md`.