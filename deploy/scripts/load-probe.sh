#!/usr/bin/env bash
set -euo pipefail

TARGET_URL="${1:?Usage: load-probe.sh <base_url> [total_requests] [delay_sec] [ring_header]}"
TOTAL="${2:-60}"
DELAY="${3:-0.2}"
RING_HEADER="${4:-}"

SUCCESS=0
FAILED=0

echo "[PROBE] Sending ${TOTAL} mixed requests (Catalog + Ordering) to ${TARGET_URL}..."
for i in $(seq 1 "$TOTAL"); do
  CLIENT_ID="user-$((i % 25))"
  if (( i % 2 == 1 )); then
    ENDPOINT="${TARGET_URL%/}/api/catalog/events"
  else
    ENDPOINT="${TARGET_URL%/}/api/orders"
  fi

  curl_args=(-s -o /dev/null -w "%{http_code}" --connect-timeout 3 --max-time 5 -A "TicketFlowProbe/${CLIENT_ID}")
  if [[ -n "$RING_HEADER" ]]; then
    curl_args+=(-H "X-Ring: ${RING_HEADER}")
  fi

  if (( i % 2 == 1 )); then
    CODE="$(curl "${curl_args[@]}" "$ENDPOINT" || echo "000")"
  else
    CODE="$(curl "${curl_args[@]}" -X POST -H "Content-Type: application/json" \
      -d "{\"eventId\":1,\"eventTitle\":\"Probe Event\",\"customerName\":\"Probe-${CLIENT_ID}\",\"quantity\":1,\"unitPrice\":49.00}" \
      "$ENDPOINT" || echo "000")"
  fi

  if [[ "$CODE" == "200" || "$CODE" == "201" ]]; then
    SUCCESS=$((SUCCESS + 1))
  else
    FAILED=$((FAILED + 1))
    echo "[PROBE] Request #${i} (${ENDPOINT}) FAILED with HTTP ${CODE}"
  fi
  sleep "$DELAY"
done

echo "[PROBE] Completed: Total=${TOTAL}, Success=${SUCCESS}, Failed=${FAILED}"
if [[ "$FAILED" -gt 0 ]]; then
  exit 1
fi
