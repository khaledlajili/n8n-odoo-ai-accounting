#!/usr/bin/env bash
# Stop the stack and remove generated local files.
# PURGE_ALL_DOCKER=true ./scripts/clean.sh   also wipes every Docker object on the machine.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "[clean] Stopping the stack and deleting its volumes..."
docker compose down -v --remove-orphans 2>/dev/null || true

if [ "${PURGE_ALL_DOCKER:-false}" = "true" ]; then
  echo "[clean] Removing all Docker data on this machine..."
  docker system prune -a --volumes -f >/dev/null 2>&1 || true
else
  docker rmi -f northstar-validator >/dev/null 2>&1 || true
fi

echo "[clean] Removing the virtualenv, sample PDFs, caches, and backups..."
rm -rf .venv .pytest_cache sample-data/invoices/*.pdf
find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
find . -type f \( -name "*.pyc" -o -name "*.pyo" -o -name "*.log" \) -delete 2>/dev/null || true
rm -rf backups tmp
echo "[clean] Done. Run ./scripts/setup.sh to start again."
