#!/usr/bin/env bash
# Shared helpers. Source this file; do not execute it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

load_env() {
  if [ ! -f "$ROOT/.env" ]; then
    echo "Missing .env. Run ./scripts/01-env.sh first."
    exit 1
  fi
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
}

wait_http() {
  local url="$1"
  local label="${2:-$url}"
  echo "  waiting for ${label}..."
  local i
  for i in $(seq 1 60); do
    if curl -fsS -o /dev/null --max-time 2 "$url"; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for ${label} (${url})"
  exit 1
}

wait_postgres() {
  local user="${1:-postgres}"
  local db="${2:-postgres}"
  echo "  waiting for PostgreSQL..."
  local i
  for i in $(seq 1 60); do
    if docker exec northstar-postgres pg_isready -U "$user" -d "$db" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "Timed out waiting for PostgreSQL."
  exit 1
}

odoo_shell() {
  docker exec -i northstar-odoo odoo shell \
    -d "${ODOO_DB_NAME:-northstar}" \
    --db_host=postgres \
    --db_port=5432 \
    --db_user="${ODOO_DB_USER:-odoo_user}" \
    --db_password="${ODOO_DB_PASSWORD:?ODOO_DB_PASSWORD missing in .env}" \
    --no-http
}
