#!/bin/sh
# Portal certificate initialization.
#
# Runs once (after keycloak-certgen and platform-api-certgen have completed)
# and produces two things in named volumes:
#
#   1. /portal-tls  — the API Portal's own serving certificate (HTTPS on
#                     :9543 / :19543). Generated once, idempotent.
#   2. /portal-ca   — the trust bundle the portal uses for its outbound TLS
#                     calls (NODE_EXTRA_CA_CERTS). Assembled from the LIVE
#                     keycloak + platform-api certificates on every run, so it
#                     can never go stale when those certificates are rotated.
#
# Why assemble instead of checking the bundle in: a fresh `docker compose up`
# generates brand-new keycloak/platform-api certificates into their certgen
# volumes. A checked-in bundle.pem would not match them and the portal's OAuth
# token exchange against https://keycloak:8443 would fail with a TLS error
# (HTTP 500 on the OIDC callback). Assembling from the live volumes removes
# that whole class of bug.
set -eu

# --- 1. Portal serving certificate (idempotent) -----------------------------
if [ -f /portal-tls/cert.pem ]; then
  echo "portal TLS cert already present, skipping generation"
else
  openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout /portal-tls/key.pem -out /portal-tls/cert.pem -days 3650 \
    -subj "/CN=api-portal" \
    -addext "subjectAltName=DNS:api-portal,DNS:localhost,IP:127.0.0.1"
  echo "portal TLS cert written"
fi
# The api-portal image runs as UID 10001 (non-root), but this init container
# runs as root, so the generated key would be root-owned and unreadable by the
# portal (EACCES on key.pem). Hand ownership to the portal's UID and keep the
# key owner-only. Done outside the generation guard so re-runs self-heal.
chown 10001 /portal-tls/key.pem
chmod 600 /portal-tls/key.pem
chmod 644 /portal-tls/cert.pem

# --- 2. Outbound trust bundle (always refreshed) ----------------------------
# The portal must trust the Keycloak token/JWKS endpoint and the platform-api
# (both self-signed). Concatenate the current certificates every run.
cat /certs-keycloak/cert.pem /certs-platform-api/cert.pem > /portal-ca/bundle.pem
chmod 644 /portal-ca/bundle.pem

# platform-api's [platform_api.http_client.tls] root_ca_file points at
# cert.pem; keep that path populated with the portal's own certificate so the
# mount layout matches the config (harmless while insecure_skip_verify=true).
cp /portal-tls/cert.pem /portal-ca/cert.pem
chmod 644 /portal-ca/cert.pem

echo "portal CA bundle written (keycloak + platform-api)"