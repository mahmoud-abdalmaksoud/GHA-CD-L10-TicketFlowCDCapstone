#!/usr/bin/env bash
set -euo pipefail

CANARY_WEIGHT="${1:?Usage: render-canary-weight.sh <0|10|30|100> [template_path] [server_name] [stable_slot]}"
TEMPLATE="${2:-/opt/ticketflow-l10/current/deploy/nginx/canary-template.conf}"
SERVER_NAME="${3:-${PROD_SERVER_NAME:?PROD_SERVER_NAME is required}}"
STABLE_SLOT="${4:-blue}"

# Dedicated directory owned by `deployer` (included once by root via `include /etc/nginx/ticketflow-l10/*.conf;`).
# Zero sudo file-copy/install/rm required! Only `nginx -t` and `systemctl reload nginx` use sudo.
NGINX_DIR="${TICKETFLOW_NGINX_DIR:-/etc/nginx/ticketflow-l10}"
TARGET_CONF="${NGINX_DIR}/ticketflow-prod.conf"
BACKUP_CONF="${NGINX_DIR}/ticketflow-prod.conf.bak"

case "$CANARY_WEIGHT" in
  0)
    SPLIT_RULE='    * stable;'
    ;;
  10)
    SPLIT_RULE='    10% canary;\n    * stable;'
    ;;
  30)
    SPLIT_RULE='    30% canary;\n    * stable;'
    ;;
  100)
    SPLIT_RULE='    * canary;'
    ;;
  *)
    echo "[NGINX] ERROR: Invalid canary weight '${CANARY_WEIGHT}'. Allowed: 0, 10, 30, 100." >&2
    exit 1
    ;;
esac

case "$STABLE_SLOT" in
  blue)
    STABLE_CATALOG_PORT=10201
    STABLE_ORDERING_PORT=10202
    STABLE_WEB_PORT=10211
    CANARY_CATALOG_PORT=10221
    CANARY_ORDERING_PORT=10222
    CANARY_WEB_PORT=10231
    ;;
  green)
    STABLE_CATALOG_PORT=10221
    STABLE_ORDERING_PORT=10222
    STABLE_WEB_PORT=10231
    CANARY_CATALOG_PORT=10201
    CANARY_ORDERING_PORT=10202
    CANARY_WEB_PORT=10211
    ;;
  *)
    echo "[NGINX] ERROR: Invalid stable_slot '${STABLE_SLOT}'. Allowed: blue, green." >&2
    exit 1
    ;;
esac

if [[ ! -f "$TEMPLATE" ]]; then
  echo "[NGINX] ERROR: Template not found: ${TEMPLATE}" >&2
  exit 1
fi

if [[ ! -d "$NGINX_DIR" || ! -w "$NGINX_DIR" ]]; then
  echo "[NGINX] ERROR: Directory not writable by current user: ${NGINX_DIR}" >&2
  exit 1
fi

TMP_CONF="$(mktemp "${NGINX_DIR}/.ticketflow-prod.conf.XXXXXX")"
trap 'rm -f "$TMP_CONF"' EXIT

sed -e "s|__CANARY_SPLIT_RULE__|${SPLIT_RULE}|g" \
    -e "s|__PROD_SERVER_NAME__|${SERVER_NAME}|g" \
    -e "s|__STABLE_CATALOG_PORT__|${STABLE_CATALOG_PORT}|g" \
    -e "s|__STABLE_ORDERING_PORT__|${STABLE_ORDERING_PORT}|g" \
    -e "s|__STABLE_WEB_PORT__|${STABLE_WEB_PORT}|g" \
    -e "s|__CANARY_CATALOG_PORT__|${CANARY_CATALOG_PORT}|g" \
    -e "s|__CANARY_ORDERING_PORT__|${CANARY_ORDERING_PORT}|g" \
    -e "s|__CANARY_WEB_PORT__|${CANARY_WEB_PORT}|g" \
    "$TEMPLATE" > "$TMP_CONF"
chmod 0644 "$TMP_CONF"

HAD_PREV=0
if [[ -f "$TARGET_CONF" ]]; then
  cp -a "$TARGET_CONF" "$BACKUP_CONF"
  HAD_PREV=1
fi

mv -f "$TMP_CONF" "$TARGET_CONF"

if ! sudo /usr/sbin/nginx -t; then
  echo "[NGINX] ERROR: nginx -t failed; restoring previous config!" >&2
  if [[ "$HAD_PREV" -eq 1 ]]; then
    mv -f "$BACKUP_CONF" "$TARGET_CONF"
  else
    rm -f "$TARGET_CONF"
  fi
  sudo /usr/sbin/nginx -t || true
  exit 1
fi

sudo /usr/bin/systemctl reload nginx
echo "[NGINX] Traffic split updated: stable_slot=${STABLE_SLOT} stable=$((100 - CANARY_WEIGHT))% canary=${CANARY_WEIGHT}% (server_name=${SERVER_NAME})"
