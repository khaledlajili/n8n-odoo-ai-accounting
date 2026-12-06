#!/usr/bin/env bash
# Create .env, the Python venv, and the sample invoice PDFs.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

if [ ! -f .env ]; then
  cp .env.example .env
  echo "[01] Created .env from .env.example"
else
  echo "[01] .env already exists; filling any leftover placeholders"
fi

python3 - <<'PY'
import re
import secrets

path = ".env"
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

placeholders = {
    "POSTGRES_PASSWORD": ("change_me_postgres_password", secrets.token_hex(24)),
    "ODOO_DB_PASSWORD": ("change_me_odoo_db_password", secrets.token_hex(24)),
    "ODOO_MASTER_PASSWORD": ("change_me_odoo_master_password", secrets.token_hex(16)),
    "ODOO_ADMIN_PASSWORD": ("change_me_odoo_admin_password", secrets.token_hex(12)),
    "N8N_DB_PASSWORD": ("change_me_n8n_db_password", secrets.token_hex(24)),
    "N8N_ENCRYPTION_KEY": ("change_me_n8n_encryption_key_hex", secrets.token_hex(32)),
    "N8N_OWNER_PASSWORD": ("change_me_n8n_owner_password", "K" + secrets.token_hex(14)),
}

for key, (placeholder, secret_val) in placeholders.items():
    pattern = rf"^({re.escape(key)}={re.escape(placeholder)})$"
    text = re.sub(pattern, lambda _m, k=key, v=secret_val: f"{k}={v}", text, flags=re.MULTILINE)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY

if [ ! -d .venv ]; then
  python3 -m venv .venv
fi
.venv/bin/pip install -q --upgrade pip
.venv/bin/pip install -q pydantic fastapi uvicorn psycopg2-binary pytest reportlab

mkdir -p sample-data/invoices
rm -f sample-data/invoices/*.pdf
.venv/bin/python3 helpers/make_sample_invoices.py

echo "[01] Ready: .env, .venv, sample-data/invoices/*.pdf"
echo "[01] Set GROQ_API_KEY in .env before step 07."
echo "[01] Next: ./scripts/02-up.sh"
