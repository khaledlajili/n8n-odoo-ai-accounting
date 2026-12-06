#!/usr/bin/env bash
# Install or upgrade the AI Invoice module.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

DB_NAME="${ODOO_DB_NAME:-northstar}"
echo "[04] Installing or upgrading northstar_demo on '${DB_NAME}'..."
docker compose exec -T odoo odoo \
  -d "$DB_NAME" \
  --db_host=postgres \
  --db_port=5432 \
  --db_user="${ODOO_DB_USER:-odoo_user}" \
  --db_password="${ODOO_DB_PASSWORD:?ODOO_DB_PASSWORD missing in .env}" \
  -i northstar_demo \
  -u northstar_demo \
  --stop-after-init

echo "[04] Restarting Odoo..."
docker compose restart odoo
wait_http "http://localhost:8069/web/login" "Odoo"
echo "[04] Module is ready. Login: ${ODOO_ADMIN_EMAIL:-admin@northstar.local}"
echo "[04] Next: ./scripts/05-chart.sh"
