# Image-Inventar und Bezugsquellen

Der Stack besteht aus **veröffentlichten** Images (werden automatisch gezogen) und
**eigenen** Images (müssen gebaut oder geladen werden). Dieses Dokument listet beides
und erklärt, wie die eigenen Images entstehen.

## Veröffentlichte Images (automatisch)

| Image | Verwendung |
|-------|------------|
| `ghcr.io/wso2/api-platform/platform-api@sha256:294164e3…` | Platform API (Digest-Pin) |
| `quay.io/keycloak/keycloak:26.0` | Keycloak (IdP) |
| `postgres:16` | PostgreSQL |
| `prom/prometheus` | Prometheus |
| `grafana/grafana` | Grafana |
| `grafana/loki:3.5.0` | Loki |
| `nginx:alpine` | Keycloak-Proxy |
| `alpine/openssl:latest` | Zertifikats-Generierung (certgen + portal-init) |
| `httpd:2.4-alpine` | Bcrypt-Hash-Erzeugung (nur in `setup.sh`) |

Diese werden von `docker compose up` automatisch bezogen.

## Eigene Images (müssen gebaut oder geladen werden)

| Image | Quelle | Grund |
|-------|--------|-------|
| `forge-acp:1.0.0` | Quellcode-Build `portals/api-control-plane` | **Kein** veröffentlichtes Image vorhanden. |
| `forge-api-portal:1.0.0` | Quellcode-Build `portals/api-portal` (Zweig `main`) | Release-Image `1.0.0` enthält die Shared-Key-Auth noch nicht (erst in `main`). |
| `forge-gateway-gateway-controller:1.2.0-otel` | Custom-Build (Policy-Katalog + OTel) | Erweiterter Policy-Katalog (65 Policies) + OTel-Analytics. |
| `forge-gateway-gateway-runtime:1.2.0-otel` | Custom-Build (Policy-Katalog + OTel) | Wie oben. |

> **Ohne diese Images startet der Stack nicht.** `setup.sh` warnt, wenn sie fehlen.

## Eigene Images bauen

### Variante A: `docker save` / `docker load` (empfohlen, wenn Images vorliegen)

Wenn die Images auf einer anderen Maschine gebaut wurden (z. B. Build-Host), können sie
als Tarball übertragen werden:

```bash
# Auf der Build-Maschine:
docker save -o forge-images.tar \
  forge-acp:1.0.0 forge-api-portal:1.0.0 \
  ghcr.io/wso2/api-platform/forge-gateway-gateway-controller:1.2.0-otel \
  ghcr.io/wso2/api-platform/forge-gateway-gateway-runtime:1.2.0-otel

# Auf der Zielmaschine:
docker load -i forge-images.tar
```

### Variante B: Aus dem Quellcode bauen

Voraussetzung: ein Clone von `wso2/api-platform` in `stack/src/api-platform`
(für ACP/Portal) bzw. das `gateway/`-Verzeichnis dieses Repo (für das Gateway-Image).

#### ACP (`forge-acp:1.0.0`)

```bash
git clone --depth 1 https://github.com/wso2/api-platform src/api-platform
cd src/api-platform
git apply ../../patches/acp-dockerfile.patch     # Dockerfile-Patch (kein apk, wget-Healthcheck)
cd ../..
docker compose build api-control-plane            # erzeugt forge-acp:1.0.0
```

Der `build:`-Abschnitt in `stack/docker-compose.yaml` setzt das Build-Arg
`VITE_MOESIF_WEB_URL=http://localhost:3001`.

#### API Portal (`forge-api-portal:1.0.0`)

Aus dem Zweig `main` von `wso2/api-platform` bauen (enthält Shared-Key-Auth). Massgebend
ist die Build-Anleitung im Quellrepo (`portals/api-portal`). Das Ergebnis muss als
`forge-api-portal:1.0.0` getaggt sein.

#### Gateway (`…:1.2.0-otel`)

Mit der nativen Toolchain (`ap`-CLI + Docker) und dem Policy-Katalog `gateway/build.yaml`:

```bash
# Im Repo-Stammverzeichnis (gateway/build.yaml liegt dort):
ap gateway image build --name forge-gateway
```

**Versionsetikett:** `ap gateway image build` erzeugt Images mit dem in `build.yaml`
gesetzten `gateway.version` (aktuell `1.2.1`). Der Stack referenziert jedoch
`…:1.2.0-otel`. Entweder neu taggen oder die Referenz im Compose anpassen:

```bash
# Option 1: gebauter Image auf das erwartete Tag umbenennen
docker tag forge-gateway-gateway-controller:<version> \
  ghcr.io/wso2/api-platform/forge-gateway-gateway-controller:1.2.0-otel
docker tag forge-gateway-gateway-runtime:<version> \
  ghcr.io/wso2/api-platform/forge-gateway-gateway-runtime:1.2.0-otel
```

> **Fallback ohne eigenen Build:** Die veröffentlichten Upstream-Images
> `ghcr.io/wso2/api-platform/gateway-controller:1.2.0` und `…gateway-runtime:1.2.0`
> (54 Policies) können ebenfalls verwendet werden. Dafür in `stack/docker-compose.yaml`
> die `image:`-Werte der Dienste `gateway-controller` und `gateway-runtime` anpassen.
> Diese enthalten **nicht** die im `1.2.0-otel`-Build zusätzlichen Policies.

## Eigene Policies einbinden

Die drei eigenen SOAP/XML-Policies (`gateway/policies/`) sind **nicht** im
`1.2.0-otel`-Image enthalten. Um sie einzubinden, `filePath:`-Einträge in
`gateway/build.yaml` ergänzen und das Gateway-Image neu bauen.
→ [`docs/changes/07-custom-policies.md`](../docs/changes/07-custom-policies.md)