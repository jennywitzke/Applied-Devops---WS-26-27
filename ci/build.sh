#!/usr/bin/env bash
# ci/build.sh: compile and package ClinicApi
set -euo pipefail
dotnet restore src/ClinicApi/ClinicApi.csproj
dotnet build src/ClinicApi/ClinicApi.csproj --configuration Release --no-restore
