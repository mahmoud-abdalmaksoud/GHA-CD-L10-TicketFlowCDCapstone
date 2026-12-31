#!/usr/bin/env bash
set -euo pipefail

LOG_FILE="${1:-/var/log/nginx/ticketflow-telemetry.log}"
MIN_SAMPLES="${2:-20}"
MAX_ERROR_RATE_PCT="${3:-2.0}"
MAX_P95_RT_SEC="${4:-1.5}"
SINCE_ISO="${SINCE_ISO:-}"
CATALOG_CANARY_PORT="${CATALOG_CANARY_PORT:-10221}"
ORDERING_CANARY_PORT="${ORDERING_CANARY_PORT:-10222}"
WEB_CANARY_PORT="${WEB_CANARY_PORT:-10231}"

if [[ ! -r "$LOG_FILE" ]]; then
  echo "[TELEMETRY] ERROR: Log file not readable: ${LOG_FILE}" >&2
  exit 1
fi

analyze_port() {
  local label="$1"
  local port="$2"
  local min_req="$3"

  local stats
  stats="$(awk -v port="$port" -v since="$SINCE_ISO" '
    BEGIN { total = 0; errs = 0 }
    {
      if (since != "" && $1 < since) next
      if ($0 ~ ("(^| )upstream=127\\.0\\.0\\.1:" port "( |$)")) {
        total++
        if ($0 ~ /(^| )status=5[0-9]{2}( |$)/) errs++
        for (i = 1; i <= NF; i++) {
          if ($i ~ /^rt=/) {
            val = substr($i, 4) + 0
            rts[total] = val
          }
        }
      }
    }
    END {
      if (total == 0) {
        print "0 0 0.00 0.000"
        exit
      }
      # Simple insertion sort for p95 on bounded telemetry slice
      for (i = 2; i <= total; i++) {
        k = rts[i]
        j = i - 1
        while (j >= 1 && rts[j] > k) {
          rts[j + 1] = rts[j]
          j--
        }
        rts[j + 1] = k
      }
      idx = int((total * 95 + 99) / 100)
      if (idx < 1) idx = 1
      if (idx > total) idx = total
      rate = (errs / total) * 100
      printf "%d %d %.2f %.3f\n", total, errs, rate, rts[idx]
    }
  ' "$LOG_FILE")"

  local total errs err_rate p95_rt
  read -r total errs err_rate p95_rt <<< "$stats"

  echo "[TELEMETRY] ${label} (port=${port}): total=${total}, errors_5xx=${errs}, error_rate=${err_rate}%, p95_rt=${p95_rt}s (min_samples=${min_req})"

  if [[ "$total" -lt "$min_req" ]]; then
    echo "[TELEMETRY] FAIL-CLOSED (${label}): Insufficient sample size (${total} < ${min_req})." >&2
    return 1
  fi

  local err_exceeded rt_exceeded
  err_exceeded="$(awk -v r="$err_rate" -v m="$MAX_ERROR_RATE_PCT" 'BEGIN { print (r > m) ? 1 : 0 }')"
  rt_exceeded="$(awk -v p="$p95_rt" -v m="$MAX_P95_RT_SEC" 'BEGIN { print (p > m) ? 1 : 0 }')"

  if [[ "$err_exceeded" -eq 1 ]]; then
    echo "[TELEMETRY] FAIL (${label}): Error rate ${err_rate}% exceeded ${MAX_ERROR_RATE_PCT}%." >&2
    return 1
  fi

  if [[ "$rt_exceeded" -eq 1 ]]; then
    echo "[TELEMETRY] FAIL (${label}): p95 latency ${p95_rt}s exceeded ${MAX_P95_RT_SEC}s." >&2
    return 1
  fi

  return 0
}

FAILED=0
analyze_port "CatalogApi" "$CATALOG_CANARY_PORT" "$MIN_SAMPLES" || FAILED=1
analyze_port "OrderingApi" "$ORDERING_CANARY_PORT" "$MIN_SAMPLES" || FAILED=1
analyze_port "WebSPA" "$WEB_CANARY_PORT" 0 || FAILED=1

if [[ "$FAILED" -ne 0 ]]; then
  echo "[TELEMETRY] CANARY GATE FAILED." >&2
  exit 1
fi

echo "[TELEMETRY] CANARY GATE PASSED."
