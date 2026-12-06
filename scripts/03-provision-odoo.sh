#!/usr/bin/env bash
# Set the Odoo admin login, create the n8n integration user, and save its API key.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

DB_NAME="${ODOO_DB_NAME:-northstar}"
ADMIN_EMAIL="${ODOO_ADMIN_EMAIL:-admin@northstar.local}"
ADMIN_PASS="${ODOO_ADMIN_PASSWORD:?ODOO_ADMIN_PASSWORD missing in .env}"
INT_USER="${ODOO_INTEGRATION_USER:-n8n@northstar.local}"
OUT_FILE="/tmp/northstar_odoo_provision.log"
rm -f "$OUT_FILE"

echo "[03] Provisioning Odoo admin and integration user..."
if ! docker exec -i \
  -e ADMIN_EMAIL="$ADMIN_EMAIL" \
  -e ADMIN_PASS="$ADMIN_PASS" \
  -e INT_USER="$INT_USER" \
  northstar-odoo odoo shell \
    -d "$DB_NAME" \
    --db_host=postgres \
    --db_port=5432 \
    --db_user="${ODOO_DB_USER:-odoo_user}" \
    --db_password="${ODOO_DB_PASSWORD:?ODOO_DB_PASSWORD missing in .env}" \
    --no-http <<'PY' > "$OUT_FILE" 2>&1
import os
import secrets

admin_email = os.environ["ADMIN_EMAIL"]
admin_pass = os.environ["ADMIN_PASS"]
int_user = os.environ["INT_USER"]

Users = env["res.users"].sudo()
admin = Users.browse(2)
if not admin.exists():
    admin = Users.search([("login", "=", "admin")], limit=1)
if not admin.exists():
    raise RuntimeError("Could not locate the Odoo admin user")

admin.write({"login": admin_email, "email": admin_email, "password": admin_pass})
print(f"ADMIN_OK:{admin.id}:{admin_email}")

group_ids = []
for xmlid in ("base.group_user", "purchase.group_purchase_user", "account.group_account_invoice"):
    group = env.ref(xmlid, raise_if_not_found=False)
    if not group:
        raise RuntimeError(f"Missing security group: {xmlid}")
    group_ids.append(group.id)

user = Users.search([("login", "=", int_user)], limit=1)
if not user:
    user = Users.create({
        "name": "n8n Integration",
        "login": int_user,
        "email": int_user,
        "password": secrets.token_urlsafe(18),
        "groups_id": [(6, 0, group_ids)],
    })
    print(f"USER_CREATED:{user.id}:{int_user}")
else:
    user.write({"email": int_user, "groups_id": [(6, 0, group_ids)]})
    print(f"USER_UPDATED:{user.id}:{int_user}")

api_key = env["res.users.apikeys"].sudo().with_user(user)._generate("rpc", "northstar-validator")
if not api_key:
    raise RuntimeError("Odoo returned an empty API key")
env.cr.commit()
print(f"API_KEY:{api_key}")
PY
then
  echo "[03] Odoo provisioning failed:"
  cat "$OUT_FILE"
  rm -f "$OUT_FILE"
  exit 1
fi

API_KEY=$(grep -E '^API_KEY:' "$OUT_FILE" | head -n1 | cut -d: -f2- | tr -d '[:space:]')
rm -f "$OUT_FILE"
if [ -z "$API_KEY" ]; then
  echo "[03] No API key was returned."
  exit 1
fi

python3 - "$API_KEY" <<'PY'
import re
import sys

api_key = sys.argv[1]
path = ".env"
with open(path, "r", encoding="utf-8") as f:
    text = f.read()
line = f"ODOO_API_KEY={api_key}"
if re.search(r"^ODOO_API_KEY=.*$", text, flags=re.MULTILINE):
    text = re.sub(r"^ODOO_API_KEY=.*$", line, text, flags=re.MULTILINE)
else:
    text += f"\n{line}\n"
with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY

echo "[03] Admin is ${ADMIN_EMAIL}. API key saved. Recreating the validator..."
docker compose up -d --force-recreate validator
wait_http "http://localhost:8001/healthz" "validator"
echo "[03] Next: ./scripts/04-module.sh"
