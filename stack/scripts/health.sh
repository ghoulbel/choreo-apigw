#!/usr/bin/env bash
# Forge — health snapshot of every component.
set -uo pipefail

echo "== Containers =="
cd "$(dirname "${BASH_SOURCE[0]}")/.."
docker compose ps --format 'table {{.Name}}\t{{.Status}}'

echo
echo "== Keycloak (http://localhost:18080/realms/forge) =="
curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://localhost:18080/realms/forge

echo
echo "== platform-api (https://localhost:9243/health) =="
curl -sk https://localhost:9243/health; echo

echo "== API Portal (https://localhost:9543) =="
curl -sk -o /dev/null -w 'HTTP %{http_code}\n' https://localhost:9543/api-portal/default

echo "== API Control Plane BFF (http://localhost:8085/healthz) =="
curl -s http://localhost:8085/healthz; echo

echo "== Gateway controller admin (http://localhost:9094/api/admin/v1/health) =="
curl -s -m 5 http://localhost:9094/api/admin/v1/health; echo

echo "== Gateway listener (https://localhost:8443) =="
curl -sk -o /dev/null -w 'HTTP %{http_code}\n' https://localhost:8443/

echo "== Gateway metrics endpoint (http://localhost:9011/metrics) =="
curl -s -m 5 -o /dev/null -w 'HTTP %{http_code}\n' http://localhost:9011/metrics

echo "== Grafana (http://localhost:3001/api/health) =="
curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://localhost:3001/api/health

echo "== Prometheus (http://localhost:9095/-/healthy) =="
curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://localhost:9095/-/healthy

echo "== Loki (http://localhost:3100/ready) =="
curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://localhost:3100/ready