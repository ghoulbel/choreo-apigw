#!/bin/sh
set -eu

if [ -f /listener/default-listener.crt ]; then
  echo "gateway listener cert already present, skipping"
  exit 0
fi

openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout /listener/default-listener.key -out /listener/default-listener.crt -days 3650 \
  -subj "/CN=forge-gateway" \
  -addext "subjectAltName=DNS:gateway-runtime,DNS:gateway-controller,DNS:localhost,IP:127.0.0.1"
cp /listener/default-listener.crt /public-certs/default-listener.pub.crt

chown -R 10001:10001 /listener /public-certs
chmod 600 /listener/default-listener.key
echo "gateway listener cert written"
