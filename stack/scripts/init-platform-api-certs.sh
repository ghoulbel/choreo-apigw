#!/bin/sh
set -eu

if [ -f /certs/cert.pem ]; then
  echo "platform-api certs already present, skipping"
  exit 0
fi

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /certs/key.pem -out /certs/cert.pem -days 3650 \
  -subj "/CN=platform-api" \
  -addext "subjectAltName=DNS:platform-api,DNS:localhost,IP:127.0.0.1"

chown -R 10001:10001 /certs
chmod 600 /certs/key.pem
echo "platform-api certs written"
