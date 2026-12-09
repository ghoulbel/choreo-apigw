#!/bin/sh
set -eu

if [ -f /keys/default-aesgcm256-v1.bin ]; then
  echo "gateway AES-GCM key already present, skipping"
  exit 0
fi

openssl rand -out /keys/default-aesgcm256-v1.bin 32

chown -R 10001:10001 /keys
chmod 600 /keys/default-aesgcm256-v1.bin
echo "gateway AES-GCM key written"
