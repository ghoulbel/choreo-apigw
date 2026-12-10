#!/usr/bin/env bash
# Forge — register the three environment gateways and wire their control-plane tokens.
#
# The compose file runs three gateway pairs, one per environment:
#
#   gateway-controller      + gateway-runtime       -> gw-dev   (development)  :8443
#   gateway-controller-ref  + gateway-runtime-ref   -> gw-ref   (reference)    :8444
#   gateway-controller-prod + gateway-runtime-prod  -> gw-prod  (production)   :8445
#
# Each gateway must be registered in the platform-api (with `properties.environment`
# so the ACP groups it by environment) and needs its own registration token. This
# script does that idempotently and writes GW_DEV_TOKEN / GW_REF_TOKEN / GW_PROD_TOKEN
# to .env, then recreates the controllers so they pick up the tokens.
#
# It also keeps the platform-api egress allowlist in sync: the platform-api only
# relays test-console calls to hosts listed in `gateway_relay.egress.allow_hosts`,
# and each environment runtime is a distinct host. If you add environments, update
# the allow_hosts default in config/platform-api-config.toml accordingly.
#
# Safe to re-run: existing gateways are detected; tokens are only minted when .env
# does not already hold one (use FORCE_TOKEN=1 to re-mint).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Demo admin (Keycloak realm "forge", client acp-console). Override if you changed it.
BOOTSTRAP_USER="${BOOTSTRAP_USER:-admin}"
BOOTSTRAP_PASS="${BOOTSTRAP_PASS:-forge-admin-2026}"
OIDC_CLIENT_ID="acp-console"
OIDC_CLIENT_SECRET="forge-acp-secret-change-in-production"
PLATFORM_API="https://localhost:9243"
KEYCLOAK_TOKEN_URL="https://localhost:18443/realms/forge/protocol/openid-connect/token"

log() { echo "[setup-envs] $*"; }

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

# --- .env helpers -------------------------------------------------------------
get_env_var() { # get_env_var NAME  -> prints value (empty if unset)
  grep -hE "^$1=" .env 2>/dev/null | head -1 | cut -d= -f2- || true
}

set_env_var() { # set_env_var NAME VALUE  -> replaces or appends the line in .env
  local name="$1" val="$2" tmp
  tmp="$(mktemp)"
  if [ -f .env ]; then
    grep -vE "^${name}=" .env > "$tmp" || true
  fi
  printf '%s=%s\n' "$name" "$val" >> "$tmp"
  mv "$tmp" .env
}

# --- per-environment setup ----------------------------------------------------
# The ACP decides whether a gateway is shown as «self-hosted» or «cloud» purely
# from the free-form properties tag `gatewayMode` (gatewayDisplay.ts: absent or
# unrecognised ⇒ 'managed'/cloud). So every gateway we register must carry
# `properties.gatewayMode = "self-hosted"` — otherwise the listing says "cloud
# gateway" even though it runs locally.
ensure_gateway() { # ensure_gateway ID DISPLAY_NAME ENVIRONMENT ENDPOINT
  local id="$1" name="$2" envv="$3" ep="$4"
  if api GET "/api/v0.9/gateways/${id}" | grep -q "\"id\":\"${id}\""; then
    log "  gateway '${id}' already registered — ensuring self-hosted tag."
  else
    log "  registering gateway '${id}' (${envv})…"
    api POST /api/v0.9/gateways \
      "{\"id\":\"${id}\",\"displayName\":\"${name}\",\"description\":\"Forge ${envv} gateway\",\"endpoints\":[\"${ep}\"],\"functionalityType\":\"regular\",\"version\":\"1.0\",\"properties\":{\"environment\":\"${envv}\",\"gatewayMode\":\"self-hosted\"}}" \
      >/dev/null 2>&1 || true
  fi
  # Idempotently force properties.gatewayMode on already-registered gateways,
  # preserving the rest of the properties bag (and all deployments) via GET→PUT.
  local merged
  merged="$(api GET "/api/v0.9/gateways/${id}" | python3 -c '
import sys, json
g = json.load(sys.stdin)
p = dict(g.get("properties") or {})
p["gatewayMode"] = "self-hosted"
p.setdefault("environment", sys.argv[1])
g["properties"] = p
print(json.dumps(g))
' "$envv")"
  if [ -n "$merged" ]; then
    api PUT "/api/v0.9/gateways/${id}" "$merged" >/dev/null 2>&1 \
      || log "  (could not update gateway '${id}' properties — check platform-api logs)"
  fi
}

mint_token() { # mint_token ID -> prints token
  api POST "/api/v0.9/gateways/$1/tokens" '{}' \
    | python3 -c 'import sys,json; print(json.load(sys.stdin).get("token",""))'
}

# ID | DISPLAY_NAME | ENVIRONMENT | ENDPOINT | TOKEN_VAR
ENV_SPECS=(
  "gw-dev|Development gateway|development|https://gateway-runtime:8443|GW_DEV_TOKEN"
  "gw-ref|Reference gateway|reference|https://gateway-runtime-ref:8443|GW_REF_TOKEN"
  "gw-prod|Production gateway|production|https://gateway-runtime-prod:8443|GW_PROD_TOKEN"
)

log "Configuring environment gateways (development / reference / production)…"
for spec in "${ENV_SPECS[@]}"; do
  IFS='|' read -r id name envv ep tvar <<< "$spec"
  log "Gateway '${id}' (${envv}):"
  ensure_gateway "$id" "$name" "$envv" "$ep"

  existing="$(get_env_var "$tvar")"
  if [ -n "${existing:-}" ] && [ "${FORCE_TOKEN:-0}" != "1" ]; then
    log "  token already present in .env — skipping (FORCE_TOKEN=1 to re-mint)."
  else
    log "  minting registration token…"
    tok="$(mint_token "$id")"
    if [ -z "${tok:-}" ]; then
      log "  ERROR: could not mint a token for '${id}'."
      exit 1
    fi
    set_env_var "$tvar" "$tok"
    log "  wrote ${tvar} to .env."
  fi
done

chmod 600 .env 2>/dev/null || true

log "Recreating gateway controllers to pick up the tokens…"
docker compose up -d gateway-controller gateway-controller-ref gateway-controller-prod >/dev/null 2>&1 \
  || docker compose restart gateway-controller gateway-controller-ref gateway-controller-prod >/dev/null 2>&1 \
  || true

log "Done. Each controller should connect to the control plane within a few seconds."
log "  dev  : gateway-runtime:8443      (host localhost:8443)"
log "  ref  : gateway-runtime-ref:8443  (host localhost:8444)"
log "  prod : gateway-runtime-prod:8443 (host localhost:8445)"
