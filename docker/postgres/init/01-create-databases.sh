#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE ROLE "${N8N_DB_USER}" WITH LOGIN PASSWORD '${N8N_DB_PASSWORD}';
    CREATE DATABASE "${N8N_DB_NAME}" OWNER "${N8N_DB_USER}";
    CREATE ROLE "${ODOO_DB_USER}" WITH LOGIN CREATEDB PASSWORD '${ODOO_DB_PASSWORD}';
EOSQL

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "${N8N_DB_NAME}" <<-EOSQL
    CREATE TABLE IF NOT EXISTS invoice_reviews (
      review_id       TEXT PRIMARY KEY,
      request_id      TEXT UNIQUE NOT NULL,
      invoice         JSONB NOT NULL,
      match_result    JSONB NOT NULL,
      status          TEXT NOT NULL,
      reviewer        TEXT,
      reason          TEXT,
      odoo_bill_id    INT,
      odoo_bill_name  TEXT,
      created_at      TIMESTAMPTZ DEFAULT NOW(),
      decided_at      TIMESTAMPTZ
    );
    ALTER TABLE invoice_reviews OWNER TO "${N8N_DB_USER}";
EOSQL

echo "[init] Roles, n8n database, and invoice_reviews are ready."
