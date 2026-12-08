#!/usr/bin/env bash
# deploy.sh <version> [prod|staging]
# Regular (recreate) deployment for ClinicApi with health check, smoke test, and automatic rollback.
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"

NEW="${1:?usage: ./deploy.sh <version> [prod|staging]}"
ENVNAME="${2:-prod}"
IMAGE_REPO="${IMAGE_REPO:-ghcr.io/jennywitzke/clinicapi}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-30}"

if [ "$ENVNAME" = "staging" ]; then
  PORT="${PORT:-8081}"
else
  PORT="${PORT:-8080}"
fi

CONTAINER="clinicapi-${ENVNAME}"
STATE=".deployed-${ENVNAME}"
PREVIOUS="$(cat "$STATE" 2>/dev/null || true)"
IMAGE="${IMAGE_REPO}:${NEW}"

wait_healthy() {
  local deadline=$((SECONDS + HEALTH_TIMEOUT))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if curl -sf "http://localhost:${PORT}/health" > /dev/null 2>&1; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}

smoke_test() {
  local body
  body="$(curl -fsS "http://localhost:${PORT}/health" 2>/dev/null)" || return 1
  [ -n "$body" ]
}

start_container() {
  local tag="$1"
  docker rm -f "$CONTAINER" > /dev/null 2>&1 || true
  docker run -d \
    --name "$CONTAINER" \
    --restart unless-stopped \
    -p "${PORT}:8080" \
    -e ASPNETCORE_ENVIRONMENT=Production \
    "${IMAGE_REPO}:${tag}" > /dev/null
}

echo "[$ENVNAME] deploying ${IMAGE} on port ${PORT} (currently: ${PREVIOUS:-none})"
start_container "$NEW"

if wait_healthy && smoke_test; then
  echo "$NEW" > "$STATE"
  echo "[$ENVNAME] SUCCESS: ${NEW} is live and healthy on http://localhost:${PORT}/health"
  if [ -n "$PREVIOUS" ] && [ "$PREVIOUS" != "$NEW" ]; then
    echo "[$ENVNAME] manual rollback command: ./deploy.sh ${PREVIOUS} ${ENVNAME}"
  fi
else
  echo "[$ENVNAME] ERROR: verification FAILED for ${NEW}" >&2
  docker logs --tail 20 "$CONTAINER" >&2 || true
  if [ -n "$PREVIOUS" ] && [ "$PREVIOUS" != "$NEW" ]; then
    echo "[$ENVNAME] rolling back automatically to ${PREVIOUS}..." >&2
    start_container "$PREVIOUS"
    if wait_healthy && smoke_test; then
      echo "[$ENVNAME] ROLLBACK SUCCEEDED: ${PREVIOUS} is serving again on http://localhost:${PORT}/health" >&2
    else
      echo "[$ENVNAME] CRITICAL: rollback to ${PREVIOUS} also failed!" >&2
    fi
  else
    docker rm -f "$CONTAINER" > /dev/null 2>&1 || true
  fi
  exit 1
fi
