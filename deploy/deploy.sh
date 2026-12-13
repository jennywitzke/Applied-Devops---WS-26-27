#!/usr/bin/env bash
# deploy.sh <test|production> <version>
# Environment variables:  IMAGE (required)   APP_API_KEY (required)   HEALTH_PATH (default /health)
set -euo pipefail
cd "$(dirname "$0")"

ENVIRONMENT="${1:?usage: deploy.sh <test|production> <version>}"
VERSION="${2:?usage: deploy.sh <test|production> <version>}"
: "${IMAGE:?IMAGE is not set}"
: "${APP_API_KEY:?APP_API_KEY is not set (is the secret defined for this environment?)}"

case "$ENVIRONMENT" in
  test)       PORT=8081 ;;
  production) PORT=8080 ;;
  *) echo "unknown environment: $ENVIRONMENT" >&2; exit 1 ;;
esac
HEALTH_PATH="${HEALTH_PATH:-/health}"
export IMAGE VERSION PORT APP_API_KEY APP_ENV="$ENVIRONMENT"

PROJECT="app-$ENVIRONMENT"
STATE_DIR="${DEPLOY_STATE_DIR:-$HOME/.deployments}"
mkdir -p "$STATE_DIR"
STATE="$STATE_DIR/$PROJECT"
PREVIOUS="$(cat "$STATE" 2>/dev/null || true)"

verify() {
  curl --fail --silent --show-error --retry 30 --retry-delay 1 --retry-all-errors \
       "http://localhost:$PORT$HEALTH_PATH" > /dev/null
}

echo "[$ENVIRONMENT] deploying $IMAGE:$VERSION (currently: ${PREVIOUS:-nothing})"
docker compose -p "$PROJECT" -f compose.yml pull
docker compose -p "$PROJECT" -f compose.yml up -d

if verify; then
  echo "$VERSION" > "$STATE"
  echo "[$ENVIRONMENT] $VERSION is live on http://localhost:$PORT"
else
  echo "[$ENVIRONMENT] verification FAILED for $VERSION" >&2
  docker compose -p "$PROJECT" -f compose.yml logs --tail 30 >&2 || true
  if [ -n "$PREVIOUS" ]; then
    echo "[$ENVIRONMENT] rolling back to $PREVIOUS" >&2
    VERSION="$PREVIOUS" docker compose -p "$PROJECT" -f compose.yml up -d
  fi
  exit 1
fi
