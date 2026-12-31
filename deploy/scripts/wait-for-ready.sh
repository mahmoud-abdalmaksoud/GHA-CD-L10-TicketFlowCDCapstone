#!/usr/bin/env bash
set -euo pipefail

HEALTH_ENDPOINT="${1:?Usage: wait-for-ready.sh <health_url> [max_attempts] [interval_sec]}"
MAX_ATTEMPTS="${2:-30}"
INTERVAL_SEC="${3:-2}"
RING_HEADER="${RING_HEADER:-}"

if ! [[ "$MAX_ATTEMPTS" =~ ^[0-9]+$ && "$MAX_ATTEMPTS" -gt 0 ]]; then
  echo "[READY] ERROR: max_attempts must be a positive integer." >&2
  exit 1
fi

last_code="000"
last_status="none"

for attempt in $(seq 1 "$MAX_ATTEMPTS"); do
  curl_args=(-sS --connect-timeout 3 --max-time 5 -w "\n%{http_code}")
  if [[ -n "$RING_HEADER" ]]; then
    curl_args+=(-H "X-Ring: ${RING_HEADER}")
  fi

  output="$(curl "${curl_args[@]}" "$HEALTH_ENDPOINT" 2>/dev/null || printf '\n000')"
  http_code="$(printf '%s\n' "$output" | tail -n1)"
  body="$(printf '%s\n' "$output" | sed '$d')"

  last_code="$http_code"
  if [[ "$http_code" == "200" ]]; then
    if status="$(printf '%s' "$body" | jq -er '.status' 2>/dev/null)"; then
      last_status="$status"
      if [[ "$status" == "Healthy" ]]; then
        echo "[READY] Healthy on attempt ${attempt}/${MAX_ATTEMPTS}: ${HEALTH_ENDPOINT}"
        exit 0
      fi
    else
      last_status="non-json-body"
    fi
  else
    last_status="http-${http_code}"
  fi

  echo "[READY] Attempt ${attempt}/${MAX_ATTEMPTS} not ready (HTTP=${last_code}, status=${last_status}): ${HEALTH_ENDPOINT}"
  if [[ "$attempt" -lt "$MAX_ATTEMPTS" ]]; then
    sleep "$INTERVAL_SEC"
  fi
done

echo "[READY] TIMEOUT after ${MAX_ATTEMPTS} attempts (last HTTP=${last_code}, status=${last_status}): ${HEALTH_ENDPOINT}" >&2
exit 1
