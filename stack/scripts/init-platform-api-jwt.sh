#!/bin/sh
set -eu

if [ -f /keys/jwt_private.pem ]; then
  echo "platform-api JWT keys already present, skipping"
  exit 0
fi

openssl genrsa -out /keys/jwt_private.pem 2048
openssl rsa -in /keys/jwt_private.pem -pubout -out /keys/jwt_public.pem
openssl rand -hex 32 > /keys/encryption.key

chown -R 10001:10001 /keys
chmod 600 /keys/jwt_private.pem /keys/encryption.key
echo "platform-api JWT keys + encryption key written"
