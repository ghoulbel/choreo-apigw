#!/usr/bin/env bash
# Forge — one-time bootstrap: makes a fresh stack turnkey.
#
# A fresh stack has no organization and no API portal, so the ACP shows
# "No organizations found" and "no portal connected". This script closes those
# gaps with the platform-api's own API:
#
#   1. Creates the "default" organization (idempotent).
#   2. Registers the "default-portal" API portal (idempotent).
#
# The three environment gateways (gw-dev / gw-ref / gw-prod) and their tokens are
# registered separately by scripts/setup-envs.sh, which start.sh runs right after
# this script.
#
# User -> organization mappings and user_idp_references rows are NOT created here:
# the platform-api auto-heals them from each token's `sub` + `organization` claims
# on first use (GetOrCreateUUID + membership heal). Only the org itself must exist.
#
# Safe to re-run: every step checks current state first.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Demo admin (Keycloak realm "forge", client acp-console). Override if you changed it.
BOOTSTRAP_USER="${BOOTSTRAP_USER:-admin}"
BOOTSTRAP_PASS="${BOOTSTRAP_PASS:-forge-admin-2026}"
OIDC_CLIENT_ID="acp-console"
OIDC_CLIENT_SECRET="forge-acp-secret-change-in-production"
PLATFORM_API="https://localhost:9243"
KEYCLOAK_TOKEN_URL="https://localhost:18443/realms/forge/protocol/openid-connect/token"

log() { echo "[bootstrap] $*"; }

# --- wait for platform-api ---------------------------------------------------
log "Waiting for platform-api (https://localhost:9243/health)…"
for i in $(seq 1 60); do
  if curl -sk "$PLATFORM_API/health" 2>/dev/null | grep -q '"status":"ok"'; then
    break
  fi
  [ "$i" = "60" ] && { log "ERROR: platform-api not healthy after 120s — is the stack up?"; exit 1; }
  sleep 2
done

# --- admin JWT from Keycloak --------------------------------------------------
log "Requesting admin token from Keycloak (user: $BOOTSTRAP_USER)…"
TOKEN=$(curl -sk -X POST "$KEYCLOAK_TOKEN_URL" \
  -d "username=${BOOTSTRAP_USER}&password=${BOOTSTRAP_PASS}&grant_type=password&client_id=${OIDC_CLIENT_ID}&client_secret=${OIDC_CLIENT_SECRET}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin).get("access_token",""))')
[ -n "$TOKEN" ] || { log "ERROR: could not obtain an admin token from Keycloak."; exit 1; }

api() { # api METHOD PATH [JSON_BODY]
  local m="$1" p="$2" b="${3:-}"
  if [ -n "$b" ]; then
    curl -sk -X "$m" "$PLATFORM_API$p" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "$b"
  else
    curl -sk -X "$m" "$PLATFORM_API$p" -H "Authorization: Bearer $TOKEN"
  fi
}

# --- 1. organization ----------------------------------------------------------
log "Checking organization 'default'…"
if api GET /api/v0.9/organizations | python3 -c 'import sys,json; d=json.load(sys.stdin); orgs=d.get("list",d.get("organizations",d if isinstance(d,list) else [])); sys.exit(0 if any((o.get("id") or o.get("handle"))=="default" for o in orgs) else 1)' 2>/dev/null; then
  log "Organization 'default' already exists — skipping."
else
  log "Creating organization 'default'…"
  api POST /api/v0.9/organizations '{"id":"default","displayName":"Default Organization","region":"Europe"}' \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print("  -> org:", d.get("id") or d.get("handle") or d)' 2>/dev/null \
    || log "  (org creation returned an unexpected response — check platform-api logs)"
fi

# --- 2. gateways -------------------------------------------------------------
# Registration of the three environment gateways (gw-dev / gw-ref / gw-prod) and
# their per-gateway tokens lives in scripts/setup-envs.sh — start.sh runs it right
# after this script. Keeping gateways there lets the multi-environment layout
# (development / reference / production) stay in one place.
log "Gateway registration is handled by scripts/setup-envs.sh."

# --- 3. API portal registration ---------------------------------------------
# The ACP's own «Create portal» page is a cloud-plugin-only route that 404s in
# the self-hosted build, so a fresh stack can never register a portal from the
# UI. Register it here via the platform-api API instead (idempotent). The
# sharedKey must be the raw key whose sha256 the portal already stores as
# APIP_AP_INTERNAL_AUTH_HASH — setup.sh generates FORGE_PORTAL_SHARED_KEY for
# exactly this. The URL is the in-cluster address the platform-api pushes to.
log "Checking API portal 'default-portal'…"
PORTAL_SHARED_KEY=$(grep -hE '^FORGE_PORTAL_SHARED_KEY=' .env secrets.env 2>/dev/null | head -1 | cut -d= -f2-)
if [ -z "${PORTAL_SHARED_KEY:-}" ]; then
  log "WARN: FORGE_PORTAL_SHARED_KEY not found in .env/secrets.env — skipping portal registration."
elif api GET /api/v0.9/api-portals/default-portal | grep -q '"id":"default-portal"'; then
  log "API portal 'default-portal' already registered — skipping."
else
  log "Registering API portal 'default-portal'…"
  api POST /api/v0.9/api-portals "{\"handle\":\"default-portal\",\"name\":\"Default Portal\",\"url\":\"https://api-portal:9543\",\"sharedKey\":\"${PORTAL_SHARED_KEY}\"}" \
    | python3 -c 'import sys,json; d=json.load(sys.stdin); print("  -> portal:", d.get("id") or d)' 2>/dev/null \
    || log "  (portal registration returned an unexpected response — check platform-api logs)"
fi

log "Bootstrap complete."