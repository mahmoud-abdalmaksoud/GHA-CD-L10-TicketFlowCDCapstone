#!/usr/bin/env bash
set -euo pipefail

SQL_FILE="${1:?Usage: check-destructive-sql.sh <sql_file>}"
ALLOW_CONTRACT="${ALLOW_CONTRACT_MIGRATION:-false}"

if [[ ! -f "$SQL_FILE" ]]; then
  echo "[SQL-GUARD] ERROR: SQL file not found: ${SQL_FILE}" >&2
  exit 1
fi

if [[ "$ALLOW_CONTRACT" == "true" ]]; then
  echo "[SQL-GUARD] WARNING: Contract migration explicitly authorized for ${SQL_FILE} (ensure verified backup exists)."
  exit 0
fi

# Strip SQL comments (-- line comments and /* block comments */) and collapse whitespace across lines
CLEAN_SQL="$(perl -0777 -pe '
  s{/\*.*?\*/}{ }gs;
  s{--[^\r\n]*}{ }g;
  s{\s+}{ }g;
' "$SQL_FILE")"

PATTERNS='DROP\s+(COLUMN|TABLE|SCHEMA|DATABASE)|sp_rename|TRUNCATE\s+TABLE|ALTER\s+TABLE\s+[^;]*\bALTER\s+COLUMN\b|DELETE\s+FROM\s+[^;]+?(?=;|$)'

MATCHES="$(printf '%s\n' "$CLEAN_SQL" | grep -Eio 'DROP[[:space:]]+(COLUMN|TABLE|SCHEMA|DATABASE)|sp_rename|TRUNCATE[[:space:]]+TABLE|ALTER[[:space:]]+TABLE[[:space:]][^;]*ALTER[[:space:]]+COLUMN' || true)"
DELETE_NO_WHERE="$(printf '%s\n' "$CLEAN_SQL" | grep -Eio 'DELETE[[:space:]]+FROM[[:space:]][^;]+' | grep -Eiv 'WHERE[[:space:]]' || true)"

if [[ -n "$MATCHES" || -n "$DELETE_NO_WHERE" ]]; then
  echo "[SQL-GUARD] BLOCKED: Destructive SQL detected in ${SQL_FILE} without ALLOW_CONTRACT_MIGRATION=true!" >&2
  [[ -n "$MATCHES" ]] && printf '%s\n' "$MATCHES" >&2
  [[ -n "$DELETE_NO_WHERE" ]] && printf '%s\n' "$DELETE_NO_WHERE" >&2
  exit 1
fi

echo "[SQL-GUARD] PASSED: No destructive SQL statements detected in ${SQL_FILE}."
