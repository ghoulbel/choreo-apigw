#!/usr/bin/env bash
# Forge — start the stack and wait for health endpoints.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[ -f .env ] && [ -f secrets.env ] || { echo "Run ./scripts/setup.sh first."; exit 1; }

echo "== docker compose up -d =="
docker compose up -d

echo "== Waiting for health (max ~120s) =="
for i in $(seq 1 60); do
  ok=0
  curl -sk https://localhost:9243/health | grep -q '"status":"ok"' || ok=1
  curl -sk -o /dev/null -w '%{http_code}' https://localhost:9543/api-portal/default | grep -Eq '200|301|302' || ok=1
  curl -s -o /dev/null -w '%{http_code}' http://localhost:8085/healthz | grep -q 200 || ok=1
  [ "$ok" = "0" ] && { echo "Core healthy after ${i}x2s."; break; }
  sleep 2
done

./scripts/health.sh
./scripts/bootstrap.sh
./scripts/setup-envs.sh
echo "Forge is up: ACP http://localhost:8085  |  Portal https://localhost:19543  |  Keycloak http://localhost:18080  |  Gateway https://localhost:8443"
