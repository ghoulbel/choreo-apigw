# Installation — Schritt für Schritt

Dieses Dokument führt von einem leeren System zum laufenden Stack. Für den schnellen
Einstieg siehe auch die [Schnellstart-Anleitung im README](../README.md#schnellstart).

## 1. Voraussetzungen prüfen

```bash
docker --version          # Docker installiert
docker compose version    # Docker Compose v2 (Plugin)
```

Bei Bedarf:

```bash
# Docker-Dienst läuft?
docker info >/dev/null && echo "Docker OK"
```

## 2. Repo besorgen

```bash
git clone https://github.com/ghoulbel/choreo-apigw.git
cd choreo-apigw
```

## 3. Eigene Images bereitstellen

Der Stack braucht vier **eigene** Images, die nicht in einer Registry veröffentlicht
sind: `forge-acp:1.0.0`, `forge-api-portal:1.0.0` und
`forge-gateway-gateway-{controller,runtime}:1.2.0-otel`.

Zwei Möglichkeiten — **wähle eine**:

### 3a. Images laden (wenn Tarball/Build-Host vorhanden)

```bash
docker load -i forge-images.tar
```

### 3b. Images aus dem Quellcode bauen

```bash
# ACP + Portal: Quellcode klonen (in stack/src/)
cd stack
git clone --depth 1 https://github.com/wso2/api-platform src/api-platform

# ACP: Dockerfile-Patch anwenden + bauen
cd src/api-platform
git apply ../../patches/acp-dockerfile.patch
cd ../..
docker compose build api-control-plane          # -> forge-acp:1.0.0

# Portal: aus Zweig main bauen (siehe Build-Anleitung im Quellrepo),
#         Ergebnis als forge-api-portal:1.0.0 taggen.

# Gateway: mit ap-CLI + gateway/build.yaml bauen (im Repo-Stammverzeichnis)
#   ap gateway image build --name forge-gateway
#   ggf. auf …:1.2.0-otel umtaggen (siehe images/README.md)
```

→ Vollständige Details und Alternativen: [`../images/README.md`](../images/README.md)

> **Prüfen:** `docker image ls | grep -E 'forge-acp|forge-api-portal|forge-gateway'`
> muss alle vier Images zeigen, bevor der Stack startet.

## 4. Einrichtung (Secrets erzeugen)

```bash
cd stack
./scripts/setup.sh
```

Das Skript erzeugt (nur bei fehlender Datei):

- **`.env`** — alle Zugangsdaten/Secrets als zufällige Werte:
  PostgreSQL-Passwort, Portal-Verschlüsselung + Session-Secret, Grafana-Passwort,
  Admin-Passwort, Keycloak-Admin-Passwort, Portal-Shared-Key + dessen Hash.
- **`secrets.env`** — Bcrypt-Hashes für die Admin-Zugänge (Controller/Platform API)
  und die OIDC-Client-Secrets.

Beide Dateien sind `.gitignore`-t und **dürfen nicht eingecheckt** werden.

> **Option:** `FORGE_SOURCE_DIR` in `.env` setzen, um den ACP-Quellcode-Build auf einen
> anderen Pfad zu richten (Standard: `../src/api-platform`).

## 5. Stack starten

```bash
./scripts/start.sh
```

Das Skript:

1. `docker compose up -d`
2. Wartet auf die Health-Endpoints (Platform API, Portal, ACP).
3. Führt `health.sh` aus (Statusübersicht aller Komponenten).
4. Führt `bootstrap.sh` aus (idempotente Ersteinrichtung — siehe unten).

Beim Start werden auch die **Zertifikate** eingerichtet:
`keycloak-certgen`, `platform-api-certgen`, `gateway-certgen`, `gateway-aesgcm` und
`portal-init` erzeugen Zertifikate + CA-Bundle in benannten Volumes.

**Bootstrap (turnkey):** Ein frischer Stack hat keine Organisation und kein registriertes
Gateway — die ACP würde «No organizations found» zeigen und der Gateway-Controller keine
Verbindung aufbauen (401). `bootstrap.sh` schliesst diese Lücke automatisch: Es meldet sich
als Admin an, legt die Organisation `default` an, registriert das Gateway `forge-gateway`
und schreibt dessen Registrierungstoken in `secrets.env`. Die Nutzer→Organisations-Zuordnung
heilt die Platform API selbst aus den Token-Claims (`sub` + `organization`). Das Skript ist
idempotent und kann gefahrlos erneut laufen (`FORCE_TOKEN=1` erzwingt ein neues Gateway-Token).

## 6. Zugriff testen

```bash
./scripts/health.sh
```

Oder manuell:

```bash
curl -sk https://localhost:9243/health                 # Platform API
curl -s  http://localhost:8085/healthz                 # ACP
curl -sk -o /dev/null -w '%{http_code}\n' https://localhost:19543/api-portal/default
curl -s  -o /dev/null -w '%{http_code}\n' http://localhost:18080/realms/forge
```

| Dienst | URL |
|--------|-----|
| ACP | http://localhost:8085 |
| API Portal | https://localhost:19543 (self-signed-Zertifikat annehmen) |
| Keycloak Admin | http://localhost:18080/admin/master/console/ |
| Grafana | http://localhost:3001 |

**Demo-Anmeldung:** `admin` / `forge-admin-2026` (auch `developer`, `consumer`).

## 7. Erste Schritte nach der Installation

1. **ACP** öffnen → mit `admin` anmelden.
2. **Gateway anbinden** (bereitstellen + Token) → [`operations.md`](operations.md).
3. **Organisation/Nutzer** prüfen (zur Laufzeit erzeugt → [`operations.md`](operations.md)).

## Update / Neuerstellung

```bash
cd stack
docker compose pull                 # veröffentlichte Images aktualisieren
docker compose up -d                # neu erstellen
# Nach Config-Änderungen: betroffene Dienste neu erstellen
docker compose up -d --force-recreate <dienst>
```

> **Hinweis:** Nach einer **Neuerzeugung des Keycloak-Containers** den
> Keycloak-Proxy neu starten (`docker compose restart keycloak-proxy`), damit er die
> neue Container-IP neu auflöst (sonst 502).