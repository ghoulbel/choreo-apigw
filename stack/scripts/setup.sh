#!/usr/bin/env bash
# Forge — one-time setup: generates .env + secrets.env, builds the custom gateway image if missing.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "== Forge setup =="

command -v docker >/dev/null || { echo "docker not found"; exit 1; }

# --- .env (hex-only values, safe for compose interpolation) ---
if [ ! -f .env ]; then
  echo "Generating .env (fresh secrets)…"
  FORGE_ADMIN_PASSWORD="forge-$(openssl rand -hex 8)"
  KEYCLOAK_ADMIN_PASSWORD="keycloak-$(openssl rand -hex 8)"
  # Portal <-> platform-api shared key: platform-api stores the raw key (encrypted)
  # and sends "Authorization: SharedKey <raw>" on publish pushes; the portal stores
  # only sha256(raw) and verifies against it. Generate both, keep them in sync.
  FORGE_PORTAL_SHARED_KEY="$(openssl rand -hex 32)"
  FORGE_PORTAL_INTERNAL_HASH="$(printf '%s' "$FORGE_PORTAL_SHARED_KEY" | sha256sum | cut -d' ' -f1)"
  cat > .env <<EOF
FORGE_POSTGRES_PASSWORD=$(openssl rand -hex 24)
FORGE_PORTAL_ENCRYPTION_KEY=$(openssl rand -hex 32)
FORGE_PORTAL_SESSION_SECRET=$(openssl rand -hex 32)
FORGE_GRAFANA_ADMIN_PASSWORD=$(openssl rand -hex 16)
FORGE_ADMIN_PASSWORD=${FORGE_ADMIN_PASSWORD}
KEYCLOAK_ADMIN_PASSWORD=${KEYCLOAK_ADMIN_PASSWORD}
FORGE_PORTAL_SHARED_KEY=${FORGE_PORTAL_SHARED_KEY}
FORGE_PORTAL_INTERNAL_HASH=${FORGE_PORTAL_INTERNAL_HASH}
# Optional: point the ACP source build at a local wso2/api-platform clone.
# Default (relative to stack/) is ../src/api-platform — see docs/changes/01-api-control-plane.md.
# FORGE_SOURCE_DIR=../src/api-platform
EOF
  chmod 600 .env
  echo ".env created (admin passwords are in it — keep it, mode 600)."
else
  echo ".env already exists — keeping it."
fi

# --- secrets.env (bcrypt hashes + OIDC secrets, \$-escaped for compose) ---
if [ ! -f secrets.env ]; then
  echo "Generating secrets.env (bcrypt hashes via httpd:2.4-alpine)…"
  # shellcheck source=/dev/null
  source .env
  HASH=$(docker run --rm httpd:2.4-alpine htpasswd -nbB admin "$FORGE_ADMIN_PASSWORD" | cut -d: -f2-)
  ESCAPED=$(printf '%s' "$HASH" | sed 's/\$/\$\$/g')
  
  # OIDC client secrets (match realm-export.json)
  ACP_OIDC_CLIENT_SECRET="forge-acp-secret-change-in-production"
  APIP_PORTAL_OIDC_CLIENT_SECRET="forge-portal-secret-change-in-production"
  APIP_CP_OIDC_CLIENT_SECRET="forge-acp-secret-change-in-production"
  
  # Escape $ for compose
  ACP_ESCAPED=$(printf '%s' "$ACP_OIDC_CLIENT_SECRET" | sed 's/\$/\$\$/g')
  PORTAL_ESCAPED=$(printf '%s' "$APIP_PORTAL_OIDC_CLIENT_SECRET" | sed 's/\$/\$\$/g')
  CP_ESCAPED=$(printf '%s' "$APIP_CP_OIDC_CLIENT_SECRET" | sed 's/\$/\$\$/g')
  
  cat > secrets.env <<EOF
APIP_CP_ADMIN_USERNAME=admin
APIP_CP_ADMIN_PASSWORD_HASH=${ESCAPED}
APIP_GW_CONTROLLER_AUTH_BASIC_ADMIN_USERNAME=admin
APIP_GW_CONTROLLER_AUTH_BASIC_ADMIN_PASSWORD_HASH=${ESCAPED}

# OIDC Client Secrets for Keycloak
ACP_OIDC_CLIENT_SECRET=${ACP_ESCAPED}
APIP_PORTAL_OIDC_CLIENT_SECRET=${PORTAL_ESCAPED}
APIP_CP_AUTH_IDP_CLIENT_SECRET=${CP_ESCAPED}
EOF
  chmod 600 secrets.env
  echo "secrets.env created."
else
  echo "secrets.env already exists — keeping it."
fi

# --- Custom images prerequisite check ---
# The stack needs three locally built images that are NOT published to a registry:
#   forge-acp:1.0.0                              (API Control Plane, built from source)
#   forge-api-portal:1.0.0                       (API Portal, built from source main)
#   forge-gateway-gateway-controller:1.2.0-otel  (Gateway controller, custom build)
#   forge-gateway-gateway-runtime:1.2.0-otel     (Gateway runtime, custom build)
# platform-api and all infrastructure images ARE published and pull automatically.
# Build/load instructions for the custom images: ../images/README.md
missing=""
for img in forge-acp:1.0.0 forge-api-portal:1.0.0 \
           ghcr.io/wso2/api-platform/forge-gateway-gateway-controller:1.2.0-otel \
           ghcr.io/wso2/api-platform/forge-gateway-gateway-runtime:1.2.0-otel; do
  docker image inspect "$img" >/dev/null 2>&1 || missing="$missing $img"
done
if [ -n "$missing" ]; then
  echo
  echo "WARNING: missing custom image(s):$missing"
  echo "Build or load them first — see images/README.md. The stack will not start without them."
fi

echo
echo "Setup done. Next: ./scripts/start.sh"
echo
echo "Keycloak Admin Console: http://localhost:18080/admin/master/console/ (admin / \$KEYCLOAK_ADMIN_PASSWORD)"
echo "ACP Console:            http://localhost:8085 (redirects to Keycloak login)"
echo "API Portal:             https://localhost:19543 (accept the self-signed certificate)"
echo "Grafana:                http://localhost:3001 (admin / \$FORGE_GRAFANA_ADMIN_PASSWORD)"
echo "Demo users:             admin / developer / consumer (passwords in docs/changes/05-keycloak.md)"