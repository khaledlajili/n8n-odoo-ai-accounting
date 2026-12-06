#!/usr/bin/env bash
# Load the demo supplier, product, and purchase order used by the sample invoices.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

SEED_USER="${ODOO_ADMIN_EMAIL:-admin@northstar.local}"
SEED_PASS="${ODOO_ADMIN_PASSWORD:?ODOO_ADMIN_PASSWORD missing in .env}"

echo "[06] Seeding Odoo..."
ODOO_URL="${ODOO_URL:-http://localhost:8069}" \
ODOO_DB="${ODOO_DB_NAME:-northstar}" \
ODOO_USER="$SEED_USER" \
ODOO_PASSWORD="$SEED_PASS" \
.venv/bin/python3 helpers/seed_data.py
echo "[06] Next: ./scripts/07-n8n.sh"
