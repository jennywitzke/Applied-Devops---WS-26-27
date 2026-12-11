#!/usr/bin/env bash
# ci/test.sh <unit|integration|e2e>
set -euo pipefail
case "${1:?usage: ci/test.sh <unit|integration|e2e>}" in
  unit)
    dotnet test tests/ClinicApi.Tests \
      --filter "Category=Unit" \
      --results-directory TestResults \
      --logger "trx;LogFileName=unit-results.trx" \
      -p:CollectCoverage=true \
      -p:Include="[ClinicApi]ClinicApi.Domain.*" \
      -p:Threshold=80 \
      -p:ThresholdType=line
    ;;
  integration)
    dotnet test tests/ClinicApi.Tests \
      --filter "Category=Integration" \
      --results-directory TestResults \
      --logger "trx;LogFileName=integration-results.trx"
    ;;
  e2e)
    : "${BASE_URL:=http://localhost:8080}"
    dotnet test tests/ClinicApi.E2E.Tests \
      --results-directory TestResults \
      --logger "trx;LogFileName=e2e-results.trx"
    ;;
  *)
    echo "unknown test level: $1" >&2
    exit 1
    ;;
esac
