#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
load_env

: "${GROQ_API_KEY:?Set GROQ_API_KEY in .env before importing n8n credentials.}"
if [ "$GROQ_API_KEY" = "change_me_groq_api_key" ]; then
  echo "Set a real GROQ_API_KEY in .env, then run ./scripts/07-n8n.sh again."
  exit 1
fi

LOCAL_CRED="/tmp/northstar-n8n-credentials.json"
REMOTE_CRED="/home/node/northstar-n8n-credentials.json"
cleanup() {
  rm -f "$LOCAL_CRED"
  docker exec -u root northstar-n8n rm -f "$REMOTE_CRED" >/dev/null 2>&1 || true
}
trap cleanup EXIT

python3 - <<'PY' > "$LOCAL_CRED"
import json
import os

creds = [{
    "id": "groq-cred",
    "name": "Groq account",
    "type": "groqApi",
    "data": {"apiKey": os.environ["GROQ_API_KEY"]},
}]
or_key = os.environ.get("OPENROUTER_API_KEY", "").strip()
if or_key and or_key != "change_me_openrouter":
    creds.append({
        "id": "openrouter-openai-cred",
        "name": "OpenRouter (via OpenAI)",
        "type": "openAiApi",
        "data": {"apiKey": or_key, "url": "https://openrouter.ai/api/v1"},
    })
print(json.dumps(creds, indent=2))
PY

chmod 600 "$LOCAL_CRED"
docker cp "$LOCAL_CRED" "northstar-n8n:${REMOTE_CRED}"
docker exec -u root northstar-n8n chmod 644 "$REMOTE_CRED"
docker exec -u node northstar-n8n n8n import:credentials --input="$REMOTE_CRED"
echo "[n8n] Credentials imported."
