# CI/CD Pipeline — ClinicApi

## 1. Pipeline Design Table

| Stage / job | Runs on | Needs | Produces | What a failure means |
|-------------|---------|-------|----------|----------------------|
| version | every event | — | `version`, `channel`, `image` | tag is not a valid SemVer version |
| build | PR, main | `version` | compiled `ClinicApi` Release output | code does not compile |
| unit | PR, main | `build` | `unit-test-results` artifact (`.trx`, 80% coverage gate) | domain rule or coverage threshold is broken |
| integration | PR, main | `build` | `integration-test-results` artifact (`.trx`) | API components do not work together |
| image + E2E | PR, main | `version`, `unit`, `integration` | Docker image `:<sha>` (pushed only from `main`) | container build, `/health`, or E2E flow failed |
| publish dev | main | `version`, `image` | `:<version>` and `:dev` tags on GHCR (no rebuild) | registry tagging failed |
| deploy test | main | `version`, `publish` | verified `test` deployment on port `8081` | container failed to start or `/health` failed |
| promote | tags (`v*`) | `version` | `rc` or release SemVer tags on GHCR (no rebuild) | commit was never tested on `main` |
| GitHub Release | tags (`v*`) | `version`, `promote` | GitHub Release with notes and deployment bundle | release creation failed |
| deploy | tags (`v*`) | `version`, `promote` | verified `test` (`rc`) or `production` (`release`, manual approval) | approval/secret missing or `/health` failed |

## 2. Architecture & Principles

* **Local parity:** Versioning, build, and tests run through `ci/version.sh`, `ci/build.sh`, and `ci/test.sh`.
* **Parallelism & isolation:** `unit tests` and `integration tests` run in parallel on clean runners; concurrency groups cancel superseded PR runs.
* **Build once, promote without rebuild:** Only `image + E2E` on `main` builds and pushes `ghcr.io/jennywitzke/clinicapi:<sha>` with OCI labels (`version`, `revision`, `source`). `publish dev` and `release.yml` re-tag the tested digest via `docker buildx imagetools create`.

## 3. Protection, Environments & Secrets

* **Branch Ruleset (`Protect main (Lab 10)`):** Blocks direct pushes to `main` and requires PRs plus passing `build`, `unit tests`, and `integration tests` checks.
* **Environments:** `test` (port `8081`, automatic from `main` and `v*-rc.*`) and `production` (port `8080`, restricted to `v*` tags with a mandatory manual approval gate).
* **Secrets & Variables:** Environment-scoped `APP_API_KEY` secrets (masked in logs) and repository variable `DEPLOY_RUNNER` (`"ubuntu-latest"`).

## 4. Deployment, Verification & Failure Drills

* **Reusable deploy & rollback:** `.github/workflows/deploy.yml` and the release bundle (`deploy/compose.yml`, `deploy/deploy.sh`) verify `http://localhost:<PORT>/health` (30 retries, `--retry-all-errors`), persist the active version in `~/.deployments/app-<env>`, and roll back automatically on failure.
* **Main pipeline (`49120582724`):** All 7 jobs passed on `e14e62388f4663c1de5dfb6c3fdc8263e4b5426e`, publishing `0.1.1-dev.1` / `dev` with verified OCI labels.
* **Release promotion:** `v0.2.0-rc.1` (`49121261382`, Pre-release -> `test`) and `v0.2.0` (`49121269851`, Latest Release -> manual approval -> `production`) share the identical digest `sha256:66323c3440d4d9012ee437cc3aba802dcdf2342187291a7bf98926ec33fdbd06`.
* **Failure Drill 1 (Rollback):** Deploying `0.2.0` to `test` with `HEALTH_PATH=/does-not-exist` failed after 30 `404` retries, automatically rolled back `app-test-app-1` to `dev`, and restored `/health`.
* **Failure Drill 2 (Merge Gate, PR `#46`):** A deliberate failing unit test failed `pipeline / unit tests` (`Required`), skipped `image + E2E` / `publish dev` / `deploy to test`, and blocked merging via `Protect main (Lab 10)`.

## 5. Maintenance

`.github/dependabot.yml` runs weekly update checks for `github-actions`, `nuget`, and `docker`.
