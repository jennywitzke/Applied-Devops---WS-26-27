# ClinicApi — Applied DevOps (WS 26/27)

[![pipeline](https://github.com/jennywitzke/Applied-Devops---WS-26-27/actions/workflows/pipeline.yml/badge.svg)](https://github.com/jennywitzke/Applied-Devops---WS-26-27/actions/workflows/pipeline.yml)

Clinic Patient and Appointment Management API (.NET 10) with an automated end-to-end CI/CD pipeline, GHCR image publishing, environment-gated deployments, and automated rollback.

## Quick Links

* **Pipeline Architecture & Operations:** [`docs/pipeline.md`](docs/pipeline.md)
* **CI/CD Workflows:** [`.github/workflows/pipeline.yml`](.github/workflows/pipeline.yml), [`.github/workflows/release.yml`](.github/workflows/release.yml), [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml)
* **Deployment Bundle:** [`deploy/compose.yml`](deploy/compose.yml), [`deploy/deploy.sh`](deploy/deploy.sh)
* **Container Registry:** `ghcr.io/jennywitzke/clinicapi`

## Local Build, Test & Deployment

    ci/version.sh && ci/build.sh && ci/test.sh unit && ci/test.sh integration
    IMAGE=ghcr.io/jennywitzke/clinicapi APP_API_KEY=<secret> ./deploy.sh test dev
    IMAGE=ghcr.io/jennywitzke/clinicapi APP_API_KEY=<secret> ./deploy.sh production 0.2.0
