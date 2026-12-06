#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
load_env

FILE="${1:?usage: $0 workflows/WF01_invoice_intake.json}"
[ -f "$FILE" ] || { echo "Workflow file not found: $FILE"; exit 1; }

NAME="$(basename "$FILE" .json)"
LOCAL_WF="/tmp/northstar_${NAME}_$$.json"
LOCAL_ALL="/tmp/northstar_wfs_$$.json"
REMOTE_WF="/home/node/northstar_${NAME}_$$.json"
REMOTE_ALL="/home/node/northstar_wfs_$$.json"
cleanup() {
  rm -f "$LOCAL_WF" "$LOCAL_ALL"
  docker exec -u root northstar-n8n rm -f "$REMOTE_WF" "$REMOTE_ALL" >/dev/null 2>&1 || true
}
trap cleanup EXIT

PG_PASS="${POSTGRES_PASSWORD:-}"
N8N_DB="${N8N_DB_NAME:-n8n_db}"
TOOL_WF_ID=$(docker exec -i -e PGPASSWORD="$PG_PASS" northstar-postgres \
  psql -U "${POSTGRES_USER:-postgres}" -d "$N8N_DB" -t -A \
  -c "SELECT id FROM workflow_entity WHERE name = 'TOOL - Accounting Assistant Actions' LIMIT 1;" \
  2>/dev/null | tr -d '[:space:]' || true)
TOOL_WF_ID="${TOOL_WF_ID:-144e05e6-875b-4f90-ade7-90a1327c8c3d}"

python3 - "$FILE" "$LOCAL_WF" "$TOOL_WF_ID" <<'PY'
import json
import os
import sys

src_path, dst_path, tool_wf_id = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src_path, "r", encoding="utf-8") as f:
    raw = f.read()
replacements = {
    "__GROQ_MODEL__": os.environ.get("GROQ_MODEL", "openai/gpt-oss-120b"),
    "__OPENROUTER_MODEL__": os.environ.get("OPENROUTER_MODEL", "meta-llama/llama-3.3-70b-instruct:free"),
    "__N8N_PUBLIC_URL__": os.environ.get("N8N_PUBLIC_URL", "http://localhost:5678").rstrip("/"),
    "http://validator:8000": os.environ.get("VALIDATOR_URL", "http://validator:8000").rstrip("/"),
    "__TOOL_WORKFLOW_ID__": tool_wf_id,
}
for old, new in replacements.items():
    raw = raw.replace(old, new)
data = json.loads(raw)
if isinstance(data, dict) and "nodes" in data and "connections" in data:
    data = [data]
elif not isinstance(data, list):
    raise SystemExit(f"Unexpected workflow JSON shape in {src_path}")
with open(dst_path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PY

docker cp "$LOCAL_WF" "northstar-n8n:${REMOTE_WF}"
docker exec -u root northstar-n8n chmod 644 "$REMOTE_WF"
docker exec -u node northstar-n8n n8n import:workflow --input="$REMOTE_WF"
docker exec -u node northstar-n8n n8n export:workflow --all --output="$REMOTE_ALL" >/dev/null
docker cp "northstar-n8n:${REMOTE_ALL}" "$LOCAL_ALL"

WF_ID=$(python3 - "$LOCAL_ALL" "$LOCAL_WF" "$NAME" <<'PY'
import json
import sys

all_path, wf_path, fallback_name = sys.argv[1], sys.argv[2], sys.argv[3]
with open(all_path, "r", encoding="utf-8") as f:
    workflows = json.load(f)
with open(wf_path, "r", encoding="utf-8") as f:
    imported = json.load(f)
wanted = []
if isinstance(imported, list) and imported and isinstance(imported[0], dict) and imported[0].get("name"):
    wanted.append(imported[0]["name"])
wanted.append(fallback_name)
for name in wanted:
    for wf in workflows:
        if wf.get("name") == name:
            print(wf["id"])
            sys.exit(0)
raise SystemExit(f"Imported workflow not found: {fallback_name}")
PY
)

docker exec -u node northstar-n8n n8n publish:workflow --id="$WF_ID" >/dev/null 2>&1 \
  || docker exec -u node northstar-n8n n8n update:workflow --id="$WF_ID" --active=true >/dev/null
echo "[n8n] Activated ${NAME} (${WF_ID})"
