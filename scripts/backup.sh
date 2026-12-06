#!/usr/bin/env bash
# ./scripts/backup.sh backup
# ./scripts/backup.sh restore backups/<stamp>
set -euo pipefail
cd "$(dirname "$0")/.."

ACTION="${1:-}"
STAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_ROOT="${BACKUP_ROOT:-backups}"

backup() {
  local dir="${BACKUP_ROOT}/${STAMP}"
  mkdir -p "$dir"
  echo "[backup] Writing ${dir}"
  docker exec -i northstar-postgres pg_dumpall -U postgres | gzip > "$dir/postgres-all.sql.gz"
  docker run --rm -v northstar_odoo_data:/data:ro -v "$PWD/$dir":/backup alpine \
    tar czf /backup/odoo_filestore.tgz -C /data .
  docker exec -u node northstar-n8n n8n export:workflow --all --output=/home/node/wf-backup.json >/dev/null 2>&1 || true
  docker cp northstar-n8n:/home/node/wf-backup.json "$dir/n8n-workflows.json" 2>/dev/null || true
  docker exec -u root northstar-n8n rm -f /home/node/wf-backup.json 2>/dev/null || true
  cp .env "$dir/env.snapshot"
  chmod 600 "$dir/env.snapshot"
  echo "[backup] Done ($(du -sh "$dir" | cut -f1))"
}

restore() {
  local dir="${1:-}"
  if [ -z "$dir" ] || [ ! -d "$dir" ]; then
    echo "Usage: $0 restore <backup-dir>"
    exit 1
  fi
  echo "This replaces PostgreSQL data and the Odoo filestore."
  read -r -p "Type yes to continue: " confirm
  [ "$confirm" = "yes" ] || { echo "Aborted."; exit 1; }
  docker compose stop n8n odoo
  gunzip -c "$dir/postgres-all.sql.gz" | docker exec -i northstar-postgres psql -U postgres >/dev/null
  docker run --rm -v northstar_odoo_data:/data -v "$PWD/$dir":/backup alpine \
    sh -c "rm -rf /data/* && tar xzf /backup/odoo_filestore.tgz -C /data"
  if [ -f "$dir/n8n-workflows.json" ]; then
    docker cp "$dir/n8n-workflows.json" northstar-n8n:/home/node/wf.json
    docker exec -u node northstar-n8n n8n import:workflow --input=/home/node/wf.json || true
    docker exec -u root northstar-n8n rm -f /home/node/wf.json || true
  fi
  docker compose up -d
  echo "[backup] Restore finished."
}

case "$ACTION" in
  backup) backup ;;
  restore) restore "${2:-}" ;;
  *) echo "Usage: $0 {backup|restore <dir>}"; exit 1 ;;
esac
