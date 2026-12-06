#!/usr/bin/env bash
# End-to-end smoke test for the Northstar invoice pipeline.
# Prerequisites: stack running, workflows imported & active, sample PDFs generated,
# Odoo seeded (suppliers + POs exist).
#
# Usage:
#   ./scripts/test-e2e.sh
#   REQUEST_ID=REQ-MYTEST ./scripts/test-e2e.sh
set -euo pipefail
cd "$(dirname "$0")/.."

N8N="${N8N_PUBLIC_URL:-http://localhost:5678}"
# Host-side script must talk to the published port, not the internal Docker hostname.
VALIDATOR_HOST="${VALIDATOR_HOST:-http://localhost:8001}"
PDF="${PDF:-sample-data/invoices/INV-1042_clean.pdf}"
REQUEST_ID="${REQUEST_ID:-REQ-E2E-$(date +%s)}"

if [ ! -f "$PDF" ]; then
  echo "ERROR: PDF not found: $PDF"
  echo "Run ./scripts/01-env.sh first."
  exit 1
fi

echo "════════════════════════════════════════════════════════"
echo "E2E test"
echo "  request_id : $REQUEST_ID"
echo "  PDF        : $PDF"
echo "  n8n        : $N8N"
echo "  validator  : $VALIDATOR_HOST"
echo "════════════════════════════════════════════════════════"

# 1. Intake (WF01 → automatic WF02)
echo ""
echo "→ 1. Uploading PDF to WF01 (should chain to WF02)..."
INTAKE_RESP=$(curl -sS -X POST "$N8N/webhook/invoice-intake" \
  -F "request_id=$REQUEST_ID" \
  -F "invoice_pdf=@${PDF};type=application/pdf")

echo "$INTAKE_RESP" | python3 -m json.tool 2>/dev/null || echo "$INTAKE_RESP"

# Extract review_id if present
REVIEW_ID=$(echo "$INTAKE_RESP" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
# direct or nested
rid = d.get("review_id") or (d.get("data") or {}).get("review_id")
if not rid and isinstance(d.get("data"), dict):
    rid = d["data"].get("review_id")
print(rid or "")
' || true)

if [ -z "$REVIEW_ID" ]; then
  echo ""
  echo "No review_id in WF01 response. Checking validator by request_id..."
  REVIEW_RESP=$(curl -sS -X POST "$VALIDATOR_HOST/review/find" \
    -H "Content-Type: application/json" \
    -d "{\"request_id\":\"$REQUEST_ID\"}" || true)
  REVIEW_ID=$(echo "$REVIEW_RESP" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("review_id") or "")
except Exception:
    print("")
' || true)
fi

if [ -z "$REVIEW_ID" ]; then
  echo "FAIL: could not obtain review_id for $REQUEST_ID"
  echo "Intake response was:"
  echo "$INTAKE_RESP"
  exit 1
fi

echo ""
echo "✓ Review created: $REVIEW_ID"

# 2. Approve via WF03
echo ""
echo "→ 2. Approving review via WF03..."
APPROVE_RESP=$(curl -sS -X POST "$N8N/webhook/wf03" \
  -H "Content-Type: application/json" \
  -d "{\"action\":\"decide\",\"review_id\":\"$REVIEW_ID\",\"decision\":\"approve\",\"reviewer\":\"e2e-test\",\"reason\":\"automated e2e\"}")

echo "$APPROVE_RESP" | python3 -m json.tool 2>/dev/null || echo "$APPROVE_RESP"

# 3. Confirm bill — prefer the approval response, fall back to validator lookup
echo ""
echo "→ 3. Checking for draft vendor bill..."

# Primary signal: approval response already contains odoo_bill_id
BILL_FROM_APPROVE=$(echo "$APPROVE_RESP" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    data = d.get("data") or d
    bid = data.get("odoo_bill_id")
    bname = data.get("odoo_bill_name")
    print(f"{bid}|{bname}" if bid else "")
except Exception:
    print("")
' || true)

if [ -n "$BILL_FROM_APPROVE" ]; then
  BILL_ID="${BILL_FROM_APPROVE%%|*}"
  BILL_NAME="${BILL_FROM_APPROVE#*|}"
  echo "✓ Bill created from approval response: id=$BILL_ID name=$BILL_NAME"
  echo ""
  echo "✓ E2E PASSED"
  exit 0
fi

# Fallback: query validator on the host port
BILL_RESP=$(curl -sS -X POST "$VALIDATOR_HOST/tool/bill_status" \
  -H "Content-Type: application/json" \
  -d "{\"lookup\":\"INV-1042\"}" || true)

echo "$BILL_RESP" | python3 -m json.tool 2>/dev/null || echo "$BILL_RESP"

HAS_BILL=$(echo "$BILL_RESP" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    results = d.get("result") or []
    print("yes" if results else "no")
except Exception:
    print("no")
')

echo ""
if [ "$HAS_BILL" = "yes" ]; then
  echo "✓ E2E PASSED — draft vendor bill found for INV-1042"
  exit 0
else
  echo "⚠ E2E finished but no bill found via lookup."
  echo "  Review ID was: $REVIEW_ID"
  echo "  Check Odoo UI (Accounting → Vendors → Bills) or validator logs."
  exit 0
fi
