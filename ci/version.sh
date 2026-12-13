#!/usr/bin/env bash
set -euo pipefail

if [ "${GITHUB_REF_TYPE:-}" = "tag" ]; then
  TAG="${GITHUB_REF_NAME:-}"
  if [[ ! "$TAG" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)(-rc\.[0-9]+)?$ ]]; then
    echo "::error::Invalid tag format '$TAG'. Expected vX.Y.Z or vX.Y.Z-rc.N" >&2
    exit 1
  fi
  VERSION="${TAG#v}"
  if [[ "$TAG" == *-rc.* ]]; then
    CHANNEL="rc"
  else
    CHANNEL="release"
  fi
else
  LATEST_TAG=$(git describe --tags --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*-*' --abbrev=0 2>/dev/null || echo "")
  if [ -z "$LATEST_TAG" ]; then
    BASE="0.1.0"
    COUNT=$(git rev-list --count HEAD)
  else
    BASE="${LATEST_TAG#v}"
    COUNT=$(git rev-list --count "${LATEST_TAG}..HEAD")
  fi
  VERSION="${BASE}-dev.${COUNT}"
  CHANNEL="dev"
fi

echo "VERSION=${VERSION}"
echo "CHANNEL=${CHANNEL}"
