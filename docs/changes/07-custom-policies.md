# 07 — Eigene Policies (SOAP / XML / Payload)

**Quelle:** Eigener Go-Quellcode (Policy SDK `github.com/wso2/api-platform/sdk/core/policy/v1alpha2`)
**Status:** 🟥angepasst (eigenentwickelte Gateway-Policies)
**Ort:** `gateway/policies/`

Diese Policies sind **nicht** Teil des Upstream-Katalogs und **nicht** im laufenden
`1.2.0-otel`-Image enthalten. Sie zeigen, wie eigene Gateway-Policies gebaut und
eingebunden werden.

## Die drei Policies

| Policy | Beschreibung |
|--------|--------------|
| **soap-to-xml** | Entfernt eine SOAP-Envelope und leitet nur das innere XML des `<Body>`-Elements weiter. Nicht-SOAP-Payloads werden mit HTTP 400 abgelehnt. |
| **xml-to-soap** | Wickelt ein eingehendes (nacktes) XML-Payload in eine SOAP-1.1-Envelope (`soap:Envelope`/`soap:Body`, Namespace `http://schemas.xmlsoap.org/soap/envelope/`) ein und setzt `Content-Type: text/xml; charset=utf-8`. |
| **transform-payload-case** | Wandelt den Text des Request-Bodys in die angegebene Gross-/Kleinschreibung um. |

`xml-to-soap` enthält Go-Quellcode (`xmltosoap.go`, `go.mod`, `go.sum`); die anderen
bestehen aus ihrer `policy-definition.yaml`.

## Einbindung in einen Gateway-Build

Eigene Policies werden über `filePath:` in `gateway/build.yaml` eingebunden (im Gegensatz
zu Hub-Policies, die `gomodule:`/`pipPackage:` verwenden). In `build.yaml` unter `policies:`:

```yaml
policies:
  # … Upstream-Policies (gomodule:) …
  - name: soap-to-xml
    filePath: ./policies/soap-to-xml
  - name: xml-to-soap
    filePath: ./policies/xml-to-soap
  - name: transform-payload-case
    filePath: ./policies/transform-payload-case
```

Danach das Imageneu bauen (im Repo-Stammverzeichnis, mit `ap`-CLI + Docker):

```bash
ap gateway image build --name forge-gateway
```

Die `filePath`-Pfade sind relativ zur `build.yaml` (`gateway/`).

## Sync-Flow in den Stack

Eigenen Policies werden erst **attachable**, wenn sie den ganzen Weg durch den Stack
laufen:

```
Gateway-Image (build.yaml)  →  Platform API  →  ACP „Sync from Gateway"
```

1. **Gateway-Image** enthält die eigene Policy (Build mit `filePath:`).
2. **Platform API** übernimmt die Policy-Definition, wenn das Gateway sich verbindet.
3. **ACP**: In der UI die eigenen Policies über **„Sync from Gateway"** übernehmen —
   das ist der **einzige** Weg, wie eigene Policies an APIs zugeordnet werden können.

> **Wichtig:** Eine Policy, die nur im Image enthalten ist, aber nicht über
> „Sync from Gateway" übernommen wurde, steht in der ACP-UI nicht zur Verfügung.

## Referenz

Ausführliche Anleitung (inkl. Policy-SDK-Konzepte und Demo-Schritten) findet sich im
Wiki des `choreo-cloud`-Repo: `wiki/demo/01-bausteine.md` (Konzepte) und
`wiki/demo/04-soap.md` (SOAP-Policy via `ap gateway image build`).