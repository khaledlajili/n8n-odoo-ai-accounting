#!/usr/bin/env bash
# Confirm the validator can authenticate to Odoo with the saved API key.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env
: "${ODOO_API_KEY:?ODOO_API_KEY is missing. Run ./scripts/03-provision-odoo.sh first.}"

echo "[08] Recreating the validator with the current .env..."
docker compose up -d --force-recreate validator
wait_http "http://localhost:8001/healthz" "validator"

echo "[08] Checking Odoo login from the validator..."
docker compose exec -T validator python3 - <<'PY'
import os
import xmlrpc.client

url = os.environ["ODOO_INTERNAL_URL"]
db = os.environ["ODOO_DB"]
user = os.environ["ODOO_USER"]
key = os.environ.get("ODOO_API_KEY", "")
uid = xmlrpc.client.ServerProxy(f"{url}/xmlrpc/2/common").authenticate(db, user, key, {})
if not uid:
    raise SystemExit("AUTH_FAIL")
print(f"AUTH_OK uid={uid}")
PY

if [ -x .venv/bin/python3 ]; then
  ODOO_URL="${ODOO_URL:-http://localhost:8069}" \
  ODOO_DB="${ODOO_DB_NAME:-northstar}" \
  ODOO_USER="${ODOO_INTEGRATION_USER:-n8n@northstar.local}" \
  ODOO_API_KEY="${ODOO_API_KEY}" \
  .venv/bin/python3 helpers/test_odoo_lookup.py
fi

echo "[08] Ready."
echo "  Odoo  http://localhost:8069   ${ODOO_ADMIN_EMAIL:-admin@northstar.local}"
echo "  n8n   http://localhost:5678   ${N8N_OWNER_EMAIL:-owner@northstar.local}"
echo "  Menu  AI Invoice"
