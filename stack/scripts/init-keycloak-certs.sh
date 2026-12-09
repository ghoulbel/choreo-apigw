#!/bin/sh
set -eu

if [ -f /certs/cert.pem ]; then
  echo "keycloak certs already present, skipping"
  exit 0
fi

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /certs/key.pem -out /certs/cert.pem -days 3650 \
  -subj "/CN=keycloak" \
  -addext "subjectAltName=DNS:keycloak,DNS:localhost,IP:127.0.0.1"

# Keycloak runs as UID 1000
chown -R 1000:0 /certs
chmod 600 /certs/key.pem
chmod 644 /certs/cert.pem
echo "keycloak certs written"