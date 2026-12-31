#!/usr/bin/env bash
set -euo pipefail

RELEASE_TAG="${1:?Usage: backup-and-migrate.sh <release_tag> <sql_file>}"
SQL_FILE="${2:?Usage: backup-and-migrate.sh <release_tag> <sql_file>}"
DB_CONTAINER="${DB_CONTAINER:-ticketflow-l10-sqlserver}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! "$RELEASE_TAG" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "[DB] ERROR: Invalid release tag format: ${RELEASE_TAG}" >&2
  exit 1
fi

if [[ ! -f "$SQL_FILE" ]]; then
  echo "[DB] ERROR: Migration SQL file not found: ${SQL_FILE}" >&2
  exit 1
fi

: "${MSSQL_SA_PASSWORD:?MSSQL_SA_PASSWORD is required for backup/verification}"
: "${DB_MIGRATOR_USER:?DB_MIGRATOR_USER is required (never fall back to sa)}"
: "${DB_MIGRATOR_PASSWORD:?DB_MIGRATOR_PASSWORD is required (never fall back to sa)}"

if [[ "$DB_MIGRATOR_USER" == "sa" ]]; then
  echo "[DB] ERROR: Refusing to run schema migrations as 'sa'. Use least-privilege tf_migrator." >&2
  exit 1
fi

# Defense-in-depth destructive SQL guardrail
if [[ -f "${SCRIPT_DIR}/check-destructive-sql.sh" ]]; then
  bash "${SCRIPT_DIR}/check-destructive-sql.sh" "$SQL_FILE"
fi

TIMESTAMP="$(date -u +%Y%m%d_%H%M%S)"
BACKUP_FILE="/var/opt/mssql/backups/TicketFlowDb_${RELEASE_TAG}_${TIMESTAMP}.bak"

cleanup() {
  docker exec "$DB_CONTAINER" rm -f /tmp/migrate.sql >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "[DB] Ensuring TicketFlowDb exists..."
docker exec "$DB_CONTAINER" mkdir -p /var/opt/mssql/backups
docker exec -e "SQLCMDPASSWORD=${MSSQL_SA_PASSWORD}" "$DB_CONTAINER" \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -r 1 -I \
  -Q "IF DB_ID('TicketFlowDb') IS NULL CREATE DATABASE [TicketFlowDb];"

echo "[DB] Starting pre-migration backup to ${BACKUP_FILE}..."
# Note: SQL Server 2022 Express does NOT support WITH COMPRESSION (raises Msg 1844).
docker exec -e "SQLCMDPASSWORD=${MSSQL_SA_PASSWORD}" "$DB_CONTAINER" \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -r 1 -I \
  -Q "BACKUP DATABASE [TicketFlowDb] TO DISK = N'${BACKUP_FILE}' WITH CHECKSUM, INIT, FORMAT;"

echo "[DB] Verifying backup integrity with RESTORE VERIFYONLY..."
docker exec -e "SQLCMDPASSWORD=${MSSQL_SA_PASSWORD}" "$DB_CONTAINER" \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -r 1 -I \
  -Q "RESTORE VERIFYONLY FROM DISK = N'${BACKUP_FILE}' WITH CHECKSUM;"

BACKUP_SIZE="$(docker exec "$DB_CONTAINER" stat -c%s "$BACKUP_FILE")"
if [[ -z "$BACKUP_SIZE" || "$BACKUP_SIZE" -le 0 ]]; then
  echo "[DB] ERROR: Backup file missing or empty: ${BACKUP_FILE}" >&2
  exit 1
fi
echo "[DB] Backup verified (${BACKUP_SIZE} bytes): ${BACKUP_FILE}"

echo "[DB] Applying migration script ${SQL_FILE} as ${DB_MIGRATOR_USER}..."
docker cp "${SQL_FILE}" "${DB_CONTAINER}:/tmp/migrate.sql"
docker exec -e "SQLCMDPASSWORD=${DB_MIGRATOR_PASSWORD}" "$DB_CONTAINER" \
  /opt/mssql-tools18/bin/sqlcmd -S localhost -U "${DB_MIGRATOR_USER}" -C -b -r 1 -I \
  -d TicketFlowDb -i /tmp/migrate.sql

echo "[DB] Migration completed successfully for ${RELEASE_TAG}."
