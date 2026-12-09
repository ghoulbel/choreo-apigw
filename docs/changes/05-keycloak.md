# 05 — Keycloak (Identity Provider)

**Quelle:** Veröffentlichtes Image `quay.io/keycloak/keycloak:26.0`
**Status:** 🟨konfiguriert (Realm-Export + Hostname-Config + nginx-Proxy)
**Ports:** Admin `http://localhost:18080`, HTTPS (intern) `8443`, HTTPS (Proxy) `https://localhost:18443`

Keycloak ist der zentrale **Identity Provider** für ACP, Portal und Gateway (JWT-Validierung).

## Änderungen

### 1. Realm-Export `forge` (`stack/config/keycloak/realm-export.json`)

Der Realm wird beim Start importiert (`--import-realm`). Der Export ist **vollständig** und
enthält alles Notwendige für einen reproduzierbaren Start:

- **Realm** `forge` (Konfiguration, Browser-Flow, Event-Config).
- **Clients:**
  | Client | Typ | Zweck |
  |--------|-----|-------|
  | `acp-console` | confidential | ACP-Anmeldung (OIDC) |
  | `api-portal` | confidential | Portal-Anmeldung (OIDC) |
  | `gateway-keymanager` | confidential | Gateway-JWKS-Keymanager |
  | `admin-cli`, `realm-management`, `security-admin-console`, `account`, `account-console`, `broker` | Standard | Keycloak-Interna |
- **Rollen** (realm): `admin`, `developer`, `consumer` (+ `default-roles-forge`,
  `offline_access`, `uma_authorization`).
- **Nutzer:** `admin`, `developer`, `consumer` (mit Passwörtern) + Service-Account-Nutzer
  der confidential Clients.
- **Protocol-Mapper** am Client `acp-console` (siehe Abschnitt 3 — entscheidend für die
  Nutzer-Identifikation).

> **Demo-Passwörter:** `admin` / `forge-admin-2026`, `developer` / `forge-dev-2026`,
> `consumer` / `forge-consumer-2026`. **Nur für Demos** — für ernsthafte Nutzung ändern.
> Der Export enthält die Password-Hashes dieser Demo-Nutzer.

> **Reproduzierbarkeit:** Der Export wurde aus der **laufenden** Instanz erzeugt
> (`kc.sh export --realm forge --users realm_file`) und enthält damit auch die zur Laufzeit
> hinzugefügten Mapper, Nutzer und Rollen — nicht nur die initiale Datei.

### 2. Hostname-Konfiguration

```yaml
KC_HOSTNAME: localhost
KC_HOSTNAME_STRICT: 'false'
KC_HTTPS_PORT: 8443
```

`KC_HOSTNAME=localhost` + `KC_HOSTNAME_STRICT=false` sorgen dafür, dass die im Token
auseinanderliedrige Frontend-Adresse korrekt ist, ohne dass Keycloak einen strikten
Host-Check erzwingt.

> **Achtung:** `KC_HOSTNAME_BACKCHANNEL_DYNAMIC=true` **nicht** verwenden — es startet mit
> dem Fehler `hostname-backchannel-dynamic must be set to false if hostname is not
> provided as full URL`, solange `KC_HOSTNAME` nicht als vollständige URL gesetzt ist.

### 3. Protocol-Mapper (im Export enthalten)

Am Client `acp-console` sind zwei Mapper besonders wichtig:

| Mapper | Typ | Zweck |
|--------|-----|-------|
| `organization claim hardcoded` | `oidc-hardcoded-claim-mapper` | Setzt den Claim `organization: default` (Organisations-Zuordnung im Token). |
| `sub claim in access token` | `oidc-usermodel-property-mapper` (`user.attribute=id`, `claim.name=sub`) | Stellt sicher, dass das **Access Token** einen `sub`-Claim (Keycloak-Nutzer-ID) enthält. |

**Warum der `sub`-Mapper nötig ist:** Standardmässig steht `sub` nur im ID-Token. Die
Platform API identifiziert Nutzer aber am `sub` im **Access Token**. Ohne diesen Mapper
vergibt sie pro Request eine zufällige UUID, die Organisations-Zuordnung bricht zusammen
(„Failed to heal organization membership"). Der Mapper legt `sub` zusätzlich ins Access Token.

### 4. nginx-Keycloak-Proxy (`keycloak-proxy`)

Weil ACP/Portal/Gateway Keycloak **browser-seitig** über `https://localhost:18443` und
**server-seitig** über `https://keycloak:8443` erreichen, übersetzt ein nginx-Proxy
(`stack/config/nginx/nginx.conf`) die Adressen:

- `proxy_redirect` / `sub_filter`: ersetzt `https://keycloak:8443` → `https://localhost:18443`
  in `Location`-Headern und JSON-antworten (Discovery-Endpoint).
- TLS-Zertifikat aus dem Volume `forge-keycloak-certs`.

> **Betrieb:** Nach einer **Neuerzeugung** des Keycloak-Containers muss der Proxy neu
> gestartet werden (`docker compose restart keycloak-proxy`), da er die alte Container-IP
> gecacht hat (Symptom: 502 Bad Gateway).

### 5. TLS-Zertifikat

Das Keycloak-Zertifikat wird vom `keycloak-certgen`-Container erzeugt
(`stack/scripts/init-keycloak-certs.sh`, `CN=keycloak`, SAN: `keycloak`, `localhost`,
`127.0.0.1`) und in das Volume `forge-keycloak-certs` geschrieben. Es ist **nicht**
eingecheckt.

## Admin-Zugang

- **URL:** `http://localhost:18080/admin/master/console/`
- **Nutzer:** `admin` · **Passwort:** `$KEYCLOAK_ADMIN_PASSWORD` (aus `.env`, von `setup.sh`
  erzeugt).

> **Hinweis:** Die Keycloak-Admin-Konsole kann in manchen Browsern einen
> „somethingWentWrong"-Client-Fehler zeigen. Die **REST-API** ist davon nicht betroffen
> (Nutzer/Realm lassen sich dort verwalten). siehe `operations.md` für API-Beispiele.