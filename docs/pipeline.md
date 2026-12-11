# CI/CD Pipeline — ClinicApi

## Pipeline Design Table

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
| deploy | tags (`v*`) | `version`, `promote` | verified `test` (`rc`) or `production` (`release`, manual approval) deployment | approval missing, secret missing, or `/health` failed |
