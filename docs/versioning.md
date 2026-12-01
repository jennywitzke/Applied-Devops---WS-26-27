# Versioning Strategy - ClinicApi

## 1. Artifacts and Registry
- **Artifact:** Multi-stage OCI container image for `ClinicApi` (.NET 10 ASP.NET Core).
- **Registry:** GitHub Container Registry (`ghcr.io/jennywitzke/clinicapi`), chosen for native GitHub Actions integration via `GITHUB_TOKEN` and full OCI digest support without rebuilding across environments.
- **Build-Once Principle:** The container image is built, tested (unit, integration, E2E), and scanned with Trivy (`HIGH`/`CRITICAL`, `--ignore-unfixed`) once in CI. Pre-release (`rc`) and production (`release`) workflows promote the exact same `sha256` digest via `docker buildx imagetools create`.

## 2. Versioning Scheme and Channels
- **Scheme:** Semantic Versioning (`MAJOR.MINOR.PATCH`) with pre-release identifiers for non-production channels.
- **`dev` (Development Channel):** Triggered on push to `main` after passing CI gates. Produces `<BASE>-dev.<COMMITS_SINCE_LAST_RELEASE>` (e.g., `0.1.0-dev.1`) and `:sha-<full-sha>` in environment `test`.
- **`rc` (Release Candidate Channel):** Triggered by annotated tag `v<MAJOR>.<MINOR>.<PATCH>-rc.<N>` (e.g., `v0.1.0-rc.1`). Promotes the tested digest to `<VERSION>` in environment `test`.
- **`release` (Production Channel):** Triggered by annotated tag `v<MAJOR>.<MINOR>.<PATCH>` (e.g., `v0.1.0`). Promotes the tested digest to `<VERSION>`, `<MAJOR>.<MINOR>`, `<MAJOR>`, and `latest` in environment `production` and creates a GitHub Release with generated notes.

## 3. Immutability and Release Governance
- **Immutability:** Published `sha256` digests and release tags (`vX.Y.Z`) are immutable and never overwritten or rebuilt in place. Fixes require a new commit on `main` and a new version.
- **No Releases from Pull Requests:** Pull request pipelines run validation and tests only; publishing and promotion jobs never run on PR events.
- **Release Authorization:** Only commits that passed `main` CI and produced a `:sha-<commit>` image in GHCR can be promoted via `v*` tags. Production deployments require manual approval from `jennywitzke`.
