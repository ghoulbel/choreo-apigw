#!/usr/bin/env bash
# Forge — stop the stack (keeps volumes and data).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
docker compose down
echo "Forge stopped. Volumes kept (docker compose down -v would DELETE all data — not doing it)."
