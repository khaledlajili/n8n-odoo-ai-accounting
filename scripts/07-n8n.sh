#!/usr/bin/env bash
# Create the n8n owner, import credentials, and publish the workflows.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

N8N_URL="${N8N_PUBLIC_URL:-http://localhost:5678}"
N8N_URL="${N8N_URL%/}"
OWNER_EMAIL="${N8N_OWNER_EMAIL:-owner@northstar.local}"
OWNER_PASS="${N8N_OWNER_PASSWORD:?N8N_OWNER_PASSWORD missing in .env}"

echo "[07] Waiting for n8n..."
until curl -fsS "${N8N_URL}/healthz" >/dev/null 2>&1 || curl -fsS "${N8N_URL}/" >/dev/null 2>&1; do
  sleep 2
done

RESP_FILE="/tmp/northstar_n8n_setup.json"
HTTP_CODE=$(curl -sS -o "$RESP_FILE" -w "%{http_code}" \
  -X POST "${N8N_URL}/rest/owner/setup" \
  -H "Content-Type: application/json" \
  -d "$(python3 -c 'import json,sys; print(json.dumps({"email": sys.argv[1], "firstName": "Northstar", "lastName": "Admin", "password": sys.argv[2]}))' "$OWNER_EMAIL" "$OWNER_PASS")" \
  || true)
BODY=$(cat "$RESP_FILE" 2>/dev/null || true)
rm -f "$RESP_FILE"

if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "201" ]; then
  echo "[07] n8n owner created: ${OWNER_EMAIL}"
elif echo "$BODY" | grep -qiE "already setup|owner.*exists|user already"; then
  echo "[07] n8n owner already exists"
else
  echo "[07] Owner setup returned HTTP ${HTTP_CODE}. Open ${N8N_URL} if the import below fails."
fi

"$(dirname "$0")/lib/n8n-import-credentials.sh"
for wf in \
  workflows/TOOL_accounting_actions.json \
  workflows/WF01_invoice_intake.json \
  workflows/WF02_supplier_po_matching.json \
  workflows/WF03_human_review_draft_bill.json \
  workflows/WF04_accounting_agent.json
do
  "$(dirname "$0")/lib/n8n-import-workflow.sh" "$wf"
done

echo "[07] Restarting n8n..."
docker compose restart n8n
until curl -fsS "${N8N_URL}/healthz" >/dev/null 2>&1 || curl -fsS "${N8N_URL}/" >/dev/null 2>&1; do
  sleep 2
done
echo "[07] Workflows are active."
echo "  URL      ${N8N_URL}"
echo "  Email    ${OWNER_EMAIL}"
echo "  Password (see N8N_OWNER_PASSWORD in .env)"
echo "[07] Next: ./scripts/08-verify.sh"
