# Upstream-Findings — WSO2 api-platform

Diese Datei sammelt Beobachtungen aus dem self-hosted Betrieb, die als
**Upstream-Issue oder PR** an `github.com/wso2/api-platform` gemeldet werden können.

- **Fork (Schreibrecht):** `github.com/ghoulbel/api-platform`
- **Arbeitskopie:** `choreo-labs/api-platform` — `origin` = Fork, `upstream` = `github.com/wso2/api-platform`
- **Workflow:** Branch von `upstream/main` → Commit → `git push origin <branch>` → `gh pr create --repo wso2/api-platform --head ghoulbel:<branch> --base main`

Status: 🔴 offen · 🟡 lokal umgangen · 🟢 upstream gefixt

---

## 1. Portal: Rollen-Claim `roles` vs. Keycloak `realm_access.roles` — 🔴

- **Datei:** `portals/api-portal/src/config/configDefaults.js:208`
- **Problem:** Default `claim_mappings.roles = 'roles'` (Top-Level-Claim). Keycloak legt
  Realm-Rollen unter `realm_access.roles` ab → `rolesFromClaims` bleibt leer →
  `isAdmin=false` → im Sidebar wird **Settings** versteckt (`sidebar.hbs`
  `{{#if profile.isAdmin}}`), `requireAdmin` liefert 403.
- **Symptom:** Der `admin`-Nutzer (der die Realm-Rolle `admin` tatsächlich hat) sieht
  keine Settings.
- **Lokal umgangen:** `[api_portal.auth.claim_mappings] roles = 'realm_access.roles'`
  in `stack/config/devportal-config.toml`.
- **Vorschlag upstream:** Default auf `realm_access.roles` ändern oder einen Fallback
  auf `realm_access.roles` einbauen, wenn der Top-Level-`roles`-Claim fehlt.

## 2. ACP: «Create portal» navigiert auf Cloud-only-Route → 404 — 🔴

- **Datei:** `portals/api-control-plane/src/routes/paths.ts:256-257`
  (`managedApiPortals(orgHandle) = /organizations/<org>/managed-api-portals`).
- **Problem:** Die Route wird in `AppRoutes.tsx` **nicht registriert** (sie ist eine
  Cloud-Plugin-Route) → «page not found». Aufrufstellen: `OrganizationHomePage.tsx:465`,
  `ProjectWelcome.tsx:408`, `ApiPortalPublicationsList.tsx:273`.
- **Symptom:** Der «Create portal»-Button führt ins Leere; ein frischer Stack kann im
  OSS-ACP kein Portal anlegen.
- **Lokal umgangen:** Portal per API registrieren (`POST /api/v0.9/api-portals`),
  automatisiert durch `scripts/bootstrap.sh` (registriert `default-portal`).

**Fix-Optionen:**

- **A — Native In-ACP-Seite (Source-Change + Rebuild):** Im OSS-ACP gibt es **keinen**
  Config-Schalter, Feature-Flag oder Plugin-Loader, um eine Seite nachzurüsten — die
  Create-Portal-UI liefert allein das proprietäre Cloud-Plugin (via `hostPort.tsx`), das
  im OSS-Build nicht enthalten ist. Eine echte In-ACP-Seite erfordert daher einen
  **Quellcode-Patch + Rebuild** von `forge-acp`: `createApiPortal`-Endpoint
  (`POST /api-portals`) + `useCreateApiPortal`-Hook + `ManagedApiPortalsPage.tsx`
  (Liste + Registrier-Formular) + Registrierung der Route `:orgHandle/managed-api-portals`
  in `AppRoutes.tsx`. Der Patch liegt versioniert in `patches/` (dieses Repo) und wird beim
  Build angewandt; ein **PR an `wso2/api-platform` ist optional**, kein Muss.
- **B — Zero-Code (aktuell):** Registrierung per API/`bootstrap.sh` — voll funktional,
  nur ohne In-ACP-Seite. Weitere Portale: `POST /api/v0.9/api-portals`.
- **C — Externes Hilfsmittel:** kleines Skript/Standalone-Seite, das die Platform-API
  aufruft (kein ACP-Source-Change). Das reine Ausblenden des toten Buttons braucht dagegen
  selbst einen Ein-Zeilen-Source-Tweak (der Button ist nicht feature-gated).

- **Vorschlag upstream:** Im OSS-Build entweder die Route registrieren (einfache
  Portal-Registrierung) oder den Button ausblenden, wenn die Extension fehlt.

## 3. Platform-API: Egress-Allowlist-Default schliesst In-Network-Gateway aus — 🔴

- **Datei:** `platform-api/config/default_config.go:288`
  (`AllowHosts: ["https://localhost:8443"]`).
- **Problem:** Ein im Netz registriertes Gateway (`https://gateway-runtime:8443`) ist
  nicht erlaubt → `REST_API_INVOKE_TARGET_NOT_ALLOWED` (HTTP 403). Im ACP erscheint das
  als «The portal is not configured to reach this gateway. Ask an administrator to allow it.»
- **Lokal umgangen:** `gateway_relay.egress.allow_hosts` in
  `stack/config/platform-api-config.toml` (inkl. `https://gateway-runtime:8443`) plus
  `gateway_relay.tls_skip_verify = true` (self-signed Gateway-Zertifikat).
- **Vorschlag upstream:** Default erweitern oder die Allowlist beim Gateway-Registrieren
  automatisch ergänzen; self-hosted-Doku für `gateway_relay.egress`.

## 4. Platform-API: Postgres-Schema wird nicht automatisch provisioniert — 🔴

- **Datei:** `platform-api/internal/server/server.go:152-160` (Schema-DDL nur für SQLite).
- **Problem:** Das Upstream-`init-platform-api-db.sql` legt nur `CREATE DATABASE
  platform_api;` an (keine Tabellen). `schema.postgres.sql` (48 Tabellen) muss manuell
  eingespielt werden → sonst Crash-Loop mit
  `relation "organizations" does not exist` bzw. `relation "events" does not exist`
  (SQLSTATE 42P01).
- **Lokal umgangen:** `db/02-init-platform-api.sql` (CREATE DATABASE + `\c platform_api`
  + vollständiges Upstream-Schema).
- **Vorschlag upstream:** Init-Script um das Schema ergänzen oder die Postgres-Provisionierung
  dokumentieren/automatisieren.

## 5. ACP: keine «Create organization»-UI (nur API) — 🔴

- **Datei/Quelle:** `portals/api-control-plane/src` — kein Treffer für
  `create.?organization`. Es gibt im OSS-ACP **keine** Oberfläche zum Anlegen einer
  Organisation. Anlegen ist nur per API möglich:
  `POST /api/v0.9/organizations { displayName, region }` (der Aufrufer wird automatisch
  als Mitglied eingetragen).
- **Problem:** Der Org-Switcher listet Organisationen nur; in Choreo-Cloud kann man
  Organisationen direkt in der UI anlegen — im OSS-ACP fehlt diese Aktion komplett.
- **Symptom:** Nutzer können im ACP keine zweite Organisation erstellen.
- **Lokal umgangen:** Organisation per API anlegen (`POST /api/v0.9/organizations`),
  automatisiert durch `scripts/bootstrap.sh` für `default`; weitere Orgs manuell per API.
- **Zusatz-Hürde (Multi-Org):** Der `organization`-Claim ist im `acp-console`-Client fest
  auf `default` verdrahtet (`oidc-hardcoded-claim-mapper`); der ACP wechselt Orgs über
  Token-Exchange. Eine zweite Org erfordert daher zusätzliche Prüfung/Anpassung des
  Claim-/Token-Exchange-Flows.
- **Vorschlag upstream:** «Create organization»-Dialog im ACP (POST + Org-Liste
  invalidieren); den Org-Claim dynamisch statt hardcoded setzen, damit Multi-Org nativ
  funktioniert.

---

## Optional — nicht aktiv umgesetzt: Environment-Promotion (Option B/C)

**Aktueller Ansatz (gewählt, zero code):** manueller Multi-Environment-Rollout —
ein Gateway pro Env (`gw-dev` / `gw-ref` / `gw-prod`, jeweils `properties.environment`
getaggt), API auf der ACP-**Deploy**-Seite sequenziell ausrollen (dev → Test → ref → prod).
Kein Code, demo-bereit.

**Warum nicht automatisch:** Environment-Promotion (dev → ref → prod) ist in der
Choreo-Cloud ein **externer Pipeline-Service** mit eigenen Cloud-Deployment-Hooks
(`portals/api-control-plane/src/api/resources/cloudDeployments/`, Host-Port `/pipelines`).
Der OSS-ACP enthält nur die Client-Hooks, nicht den Dienst — deshalb kein Promote-Button.

**Option B — pragmatischer «Promote to <env>»-Button (mittel):**
Ergänzt im ACP eine Aktion, die das API auf das Gateway der nächsten Umgebung deployt
(bestehende platform-api-Deployment-API). Benötigt: eigene Env-Liste (dev/ref/prod),
eine Deploy-auf-Env-Funktion, ACP-Rebuild. Kleiner Fork-Branch, optional als PR.

**Option C — vollständige Pipeline (gross, Upstream-Feature):**
Environment-Definitionen, Promotion-Regeln/Approvals, Pipeline-Service + API + UI,
Deployment-Historie pro Env. Nur sinnvoll, wenn ein echter Produktbedarf besteht —
kein Quick-Patch.

**Best-Practice-Referenz (SOTA):**
Build-once/promote-immutable Artefakte, GitOps (Argo CD/Flux), Progressive Delivery
(Canary/Blue-Green, metrik-gated), Approval-Gates vor Prod, Environment-Parität und
getrennte Credentials/Config pro Env.
