# Betrieb (Operations)

Dieses Dokument beschreibt Betriebsabläufe: Gateway-Anbindung, Zur-Laufzeit-Erzeugung
von Zuständen, Fehlerbehebung und Wiederherstellung.

## Gateway anbinden

Das Gateway verbindet sich mit der Platform API. Die Anbindung erfolgt einmalig nach
der Installation:

### 1. Gateway in der ACP bereitstellen

ACP öffnen (http://localhost:8085) → **„Connect an API gateway"** → Gateway
`forge-gateway` (Version `api-gateway v2026.09.24`) bereitstellen.

### 2. Registrierungs-Token erzeugen

```bash
# Admin-Token von Keycloak holen
TOKEN=$(curl -sk -X POST "https://localhost:18443/realms/forge/protocol/openid-connect/token" \
  -d "username=admin&password=forge-admin-2026&grant_type=password&client_id=acp-console&client_secret=forge-acp-secret-change-in-production" \
  | python3 -c "import sys,json; print(json.load(sys.stdin)['access_token'])")

# Gateway registrieren (falls noch nicht vorhanden) + Token erzeugen
curl -sk -X POST "https://localhost:9243/api/v0.9/gateways/forge-gateway/tokens" \
  -H "Authorization: Bearer $TOKEN"
```

> Maximal **2 aktive Tokens** pro Gateway. Der Token wird nur **einmal** im Klartext
> zurückgegeben.

### 3. Token eintragen + Controller neu erstellen

Den Token in `stack/secrets.env` als `APIP_GW_CONTROLLER_CONTROLPLANE_TOKEN=` eintragen,
dann:

```bash
cd stack
docker compose up -d gateway-controller   # neu erstellen (env_file change)
docker compose logs gateway-controller | grep -i "connected"
```

Erwartet: `Connection state changed … to=connected`.

> **Hinweis:** `secrets.env` ist `.gitignore`-t. Den Token **nicht** einchecken.

## Zur Laufzeit erzeugte Zustände

Folgende Daten werden **nicht** aus dem Repo initialisiert, sondern zur Laufzeit erzeugt
(über ACP/Platform-API oder, für die Demo, per Hand):

| Zustand | Wo | Tabelle |
|---------|-----|---------|
| Organisation `default` | Platform API | `organizations` |
| Nutzer→Organisations-Zuordnung | Platform API | `user_idp_references`, `user_organization_mappings` |
| Gateway-Registrierung + Token | Platform API | `gateways`, `gateway_tokens` |
| Portal-Registrierung + Shared-Key | Platform API | `api_portals` |

**Wichtig — `sub`-Claim:** Die Platform API identifiziert Nutzer am `sub`-Claim im
**Access Token**. Dieser wird per Keycloak-Protocol-Mapper sichergestellt
(`sub claim in access token`, → [`changes/05-keycloak.md`](changes/05-keycloak.md)).
Fehlt er, vergibt die Platform API pro Request eine zufällige UUID und die
Organisations-Zuordnung bricht zusammen.

## Fehlerbehebung

### Portal: HTTP 500 beim OIDC-Callback (`Failed to obtain access token`)

**Ursache:** Das CA-Bundle (`forge-portal-ca`) enthält ein veraltetes Keycloak-Zertifikat
(z. B. nach Neuerzeugung des Keycloak-Zertifikats).

**Lösung:** `portal-init` neu ausführen — es setzt das Bundle aus den **liven**
Zertifikats-Volumes neu zusammen:

```bash
cd stack
docker compose up -d --force-recreate portal-init
docker compose restart api-portal
```

### Keycloak-Proxy: 502 Bad Gateway

**Ursache:** Der nginx-Proxy hat die alte Container-IP von Keycloak gecacht (nach
Keycloak-Neuerzeugung).

**Lösung:**

```bash
cd stack
docker compose restart keycloak-proxy
```

### Gateway-Controller: 401 / „invalid or revoked token"

**Ursache:** Der Registrierungs-Token ist ungültig — typischerweise weil die
Platform-API-Datenbank (z. B. durch eine schema-only-Wiederherstellung) ihre Daten
verloren hat und der Token nicht mehr in `gateway_tokens` existiert.

**Lösung:** Gateway neu registrieren, neuen Token erzeugen, `secrets.env` aktualisieren,
Controller neu erstellen → siehe [„Gateway anbinden"](##gateway-anbinden).

### ACP: „No organizations found"

**Ursache:** Der angemeldete Nutzer ist nicht mit einer Organisation verknüpft — oft weil
die Zur-Laufzeit-Zuordnungen fehlen (siehe oben) oder der `sub`-Claim fehlt.

**Lösung:** Sicherstellen, dass der `sub`-Claim-Mapper aktiv ist
([`changes/05-keycloak.md`](changes/05-keycloak.md)) und die Nutzer-Organisations-Zuordnung
in der Platform API existiert.

### Keycloak-Admin-Konsole: „somethingWentWrong"

**Ursache:** Client-seitiger JavaScript-Fehler in der Admin-Konsole (bekannt in manchen
Keycloak-26.x-Konfigurationen). Die **REST-API** ist davon nicht betroffen.

**Lösung:** Cache/Cookies leeren oder Inkognito-Modus versuchen. Für Verwaltung die
REST-API nutzen:

```bash
# Admin-Token (master realm)
TOKEN=$(curl -s -X POST http://localhost:18080/realms/master/protocol/openid-connect/token \
  -d "username=admin&password=$KEYCLOAK_ADMIN_PASSWORD&grant_type=password&client_id=admin-cli" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])')

# Nutzer im forge-Realm auflisten
curl -s http://localhost:18080/admin/realms/forge/users -H "Authorization: Bearer $TOKEN" | python3 -m json.tool
```

### Config-Änderung wirkt nicht

**Ursache:** Container müssen **neu erstellt** werden, damit Env-Variablen/Mounts greifen.

**Lösung:**

```bash
cd stack
docker compose up -d --force-recreate <dienst>
```

## Wiederherstellung (Database Recovery)

Das Platform-API-Schema wird beim Start **automatisch** erzeugt
(`execute_schema_ddl=true`). Für eine **frische** Installation ist keine manuelle
Schema-Einspielung nötig.

Wenn eine **bestehende** Datenbank defekt ist (z. B. nach einem fehlgeschlagenen Update),
kann ein Schema-Dump einer intakten Instanz eingespielt werden. Solche
Wiederherstellungs-Artefakte sind **nicht** Teil des Repo (sie enthalten
instanz-spezifische Daten).

> **Empfehlung:** Für produktive Umgebungen regelmässige `pg_dump`-Backups der drei
> Datenbanken (`platform_api`, `api_portal`, `keycloak`) einrichten.

## Logs einsehen

```bash
cd stack
docker compose logs --tail 50 <dienst>          # einzelner Dienst
docker compose logs -f gateway-controller        # folgen
docker compose ps                                # Status aller Container
./scripts/health.sh                              # Health-Übersicht
```

## Backups

```bash
# Datenbank-Dump (Beispiel platform_api)
docker compose exec -T postgres pg_dump -U postgres platform_api > platform_api.sql

# Volumes sichern (alle Daten)
docker run --rm -v forge_postgres:/data -v $(pwd):/backup alpine \
  tar czf /backup/postgres-volume.tar.gz -C /data .
```