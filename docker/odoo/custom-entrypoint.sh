#!/usr/bin/env bash
set -euo pipefail

CONF="/etc/odoo/odoo.conf"
TMPCONF="/tmp/odoo.conf"

# Write the master password into odoo.conf when that file is writable.
# If it is not, continue. The database filter is passed on the command line.
if [ -n "${ODOO_MASTER_PASSWORD:-}" ] && [ -f "$CONF" ]; then
  if cp "$CONF" "$TMPCONF" 2>/dev/null; then
    if grep -qE '^[[:space:]]*admin_passwd[[:space:]]*=' "$TMPCONF"; then
      sed -i "s|^[[:space:]]*admin_passwd[[:space:]]*=.*|admin_passwd = ${ODOO_MASTER_PASSWORD}|" "$TMPCONF"
    else
      printf '\nadmin_passwd = %s\n' "${ODOO_MASTER_PASSWORD}" >> "$TMPCONF"
    fi
    # Try to put it back; ignore failure
    cp "$TMPCONF" "$CONF" 2>/dev/null || true
  fi
fi

if [ "${1:-}" != "odoo" ]; then
  set -- odoo "$@"
fi

exec /entrypoint.sh "$@"
