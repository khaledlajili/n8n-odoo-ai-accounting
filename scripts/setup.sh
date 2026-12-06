#!/usr/bin/env bash
# Run the full local setup in order.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"

steps=(
  02-up.sh
  03-provision-odoo.sh
  04-module.sh
  05-chart.sh
  06-seed.sh
  07-n8n.sh
  08-verify.sh
)

for step in "${steps[@]}"; do
  echo ""
  echo "========== ${step} =========="
  "$DIR/$step"
done

echo ""
echo "Setup finished."
