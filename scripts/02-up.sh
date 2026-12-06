#!/usr/bin/env bash
# Build images, create the Odoo database on a fresh volume, and start the stack.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

DB_NAME="${ODOO_DB_NAME:-northstar}"
PG_SUPER="${POSTGRES_USER:-postgres}"
PG_DB="${POSTGRES_DB:-postgres}"
SAFE_DB_NAME="${DB_NAME//\'/\'\'}"

echo "[02] Building images and starting PostgreSQL..."
docker compose build
docker compose up -d postgres
wait_postgres "$PG_SUPER" "$PG_DB"

if [ "${AUTO_INIT_ODOO:-true}" = "true" ]; then
  DB_EXISTS=$(docker exec -i northstar-postgres psql -U "$PG_SUPER" -d "$PG_DB" -t -A \
    -c "SELECT 1 FROM pg_database WHERE datname='${SAFE_DB_NAME}';" | tr -d '[:space:]' || true)
  if [ "$DB_EXISTS" != "1" ]; then
    echo "[02] Creating Odoo database '${DB_NAME}'..."
    docker compose run --rm --no-deps odoo \
      odoo -d "$DB_NAME" -i contacts,account,purchase,northstar_demo --without-demo=all --stop-after-init
  else
    echo "[02] Odoo database '${DB_NAME}' already exists"
  fi
fi

echo "[02] Starting the stack..."
docker compose up -d
wait_http "http://localhost:8001/healthz" "validator"
docker compose ps
echo "[02] Stack is up."
echo "  Odoo      http://localhost:8069"
echo "  n8n       http://localhost:5678"
echo "  Validator http://localhost:8001/healthz"
echo "[02] Next: ./scripts/03-provision-odoo.sh"
