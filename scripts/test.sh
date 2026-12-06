#!/usr/bin/env bash
# Run the validator unit tests, then post the three sample invoices.
# Optional: ./scripts/test.sh e2e
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
load_env

echo "[test] Unit tests"
.venv/bin/pytest -q

if [ "${1:-}" = "unit" ]; then
  exit 0
fi

URL="${N8N_PUBLIC_URL:-http://localhost:5678}/webhook/invoice-intake"
echo "[test] Sample invoices"
for f in INV-1042_clean INV-1043_mismatch INV-1044_missing_fields; do
  echo "=== ${f} ==="
  curl -sS -X POST "$URL" \
    -F "request_id=REQ-${f}" \
    -F "invoice_pdf=@sample-data/invoices/${f}.pdf;type=application/pdf" \
    | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception as err:
    print("non-JSON response:", err)
    sys.exit(0)
print("status  :", data.get("status"))
print("errors  :", data.get("errors"))
print("warnings:", data.get("warnings"))
'
done

if [ "${1:-}" = "e2e" ]; then
  "$ROOT/scripts/test-e2e.sh"
fi
