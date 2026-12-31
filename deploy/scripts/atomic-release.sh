#!/usr/bin/env bash
set -euo pipefail

RELEASE_TAG="${1:?Usage: atomic-release.sh <release_tag> <source_dir>}"
SOURCE_DIR="${2:?Usage: atomic-release.sh <release_tag> <source_dir>}"
BASE_DIR="${TICKETFLOW_BASE_DIR:-/opt/ticketflow-l10}"
RELEASE_DIR="${BASE_DIR}/releases/${RELEASE_TAG}"

if [[ ! "$RELEASE_TAG" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "[RELEASE] ERROR: Invalid release tag: ${RELEASE_TAG}" >&2
  exit 1
fi

if [[ ! -d "$SOURCE_DIR" ]]; then
  echo "[RELEASE] ERROR: Source directory not found: ${SOURCE_DIR}" >&2
  exit 1
fi

mkdir -p "${BASE_DIR}/releases" "${BASE_DIR}/logs"

if [[ -d "$RELEASE_DIR" ]]; then
  echo "[RELEASE] ERROR: Immutable release directory already exists: ${RELEASE_DIR}" >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d "${BASE_DIR}/releases/.tmp-${RELEASE_TAG}.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT
cp -a "${SOURCE_DIR}/." "${STAGE_DIR}/"
mv "$STAGE_DIR" "$RELEASE_DIR"

ln -sfn "${RELEASE_DIR}" "${BASE_DIR}/current"
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) release=${RELEASE_TAG} dir=${RELEASE_DIR}" >> "${BASE_DIR}/logs/deployments.log"

# Prune old releases beyond last 5, ALWAYS protecting the active `current` symlink target
ACTIVE_DIR="$(readlink -f "${BASE_DIR}/current" || true)"
cd "${BASE_DIR}/releases"
COUNT=0
while IFS= read -r dir; do
  [[ -z "$dir" || "$dir" == .tmp-* ]] && continue
  COUNT=$((COUNT + 1))
  if [[ "$COUNT" -gt 5 ]]; then
    FULL_PATH="$(readlink -f "$dir" || true)"
    if [[ -n "$ACTIVE_DIR" && "$FULL_PATH" == "$ACTIVE_DIR" ]]; then
      echo "[RELEASE] Protecting active release from pruning: ${FULL_PATH}"
      continue
    fi
    rm -rf -- "$dir"
  fi
done < <(ls -1dt */ 2>/dev/null || true)

echo "[RELEASE] Atomic symlink updated: ${BASE_DIR}/current -> ${RELEASE_DIR}"
