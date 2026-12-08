# Deployment Strategy — ClinicApi

## 1. Chosen Strategy and Justification

**Selected strategy:** **Regular (recreate) deployment** with an automated health check, smoke test, and tested rollback (`deploy.sh`).

### Project Context
* **Team size:** 1 developer (solo student project, single maintainer).
* **Traffic profile:** Academic/demo API with no continuous production traffic or strict SLA.
* **Downtime tolerance:** Short maintenance windows of a few seconds are fully acceptable.
* **Hardware & infrastructure:** Single Docker host (local or single VM) without a load balancer cluster, reverse-proxy fleet, or dedicated observability stack.

### Evidence from Lab 9 Measurements (`deploy-demo` & `ClinicApi`)
Before choosing, all four rollout strategies and A/B testing were benchmarked under live traffic in `deploy-demo`:

| Strategy | Clean Rollout | Broken Release (`2.1.0-broken`) | Flaky Release (`2.2.0-flaky` / `2.3.0-flaky5`) | Rollback Speed | Operational Overhead |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Regular (recreate)** *(chosen)* | Brief stop/start downtime (~2 s measured on `ClinicApi`) | Container fails health check; `deploy.sh` restores previous image automatically | Requires smoke test / post-deploy checks | **1.92 s** manual / **8.54 s** automatic (incl. 5 s timeout) | Minimal: 1 container, 1 script, no router |
| **Blue-Green** | `0` errors (`38`x `1.0.0`, `262`x `2.0.0`) | Blocked before switch (`400`x `2.0.0`, `0` errors) | `2.2.0-flaky` blocked by smoke test; `2.3.0-flaky5` slipped through -> `3`x HTTP 500 during 22 s before manual switch | Instant (`< 1 s`), `0` errors (`33`x `2.0.0`, `117`x `1.0.0`) | 2x container footprint + nginx router & state management |
| **Canary** | `0.0%` error rate across `5% -> 25% -> 50% -> 100%` | Aborted at 0% health check | Auto-aborted at 5% stage: only `11` of `400` requests (`2.75%`) failed (`canary` error rate `52.4%`) | Instant (route back to `stable`) | Requires steady live traffic (small samples of 30 req fluctuated `6.7%-20.0%`), router logs, and automated metric gating |
| **Rolling** | `0` errors (`28`x `1.0.0`, `572`x `2.0.0`) | Stopped on first surge container (`300`x `2.0.0`, `0` errors) | Health check missed 50% errors on `/` -> replaced all 4 instances (`275`x HTTP 500, `45.8%`) | **26.92 s** (must roll forward again across all replicas) | Multiple replicas + dynamic upstream reload; slow rollback |

**Why Regular Deployment wins for `ClinicApi`:**
* **Canary** and **A/B testing** need sustained real user traffic to produce statistically meaningful signals (in Lab 9 Task 5, even a `+4.95` percentage-point difference was not significant at `n=159` on a 10% split). Without live users, canary gating has nothing to measure.
* **Blue-Green** and **Rolling** eliminate a ~2-second restart window at the cost of running an nginx reverse proxy, multiple concurrent containers, and extra routing configuration that a single developer has no operational reason to maintain for a non-critical service.
* **Regular deployment with `deploy.sh`** delivers a deterministic, single-command release with an automated `/health` gate and a sub-2-second rollback while keeping operations simple enough for one person to run reliably.

---

## 2. Deployment Procedure

### Manual / Host Execution (One Command)
```bash
./deploy.sh <version> [prod|staging]
```

Example:
```bash
./deploy.sh 0.1.1 prod
```

What `deploy.sh` does step-by-step:
1. Records the currently active tag from `.deployed-<env>` as the rollback target.
2. Replaces the container `clinicapi-<env>` with `ghcr.io/jennywitzke/clinicapi:<version>` on port `8080` (`prod`) or `8081` (`staging`).
3. Polls `GET /health` until HTTP `200` is returned (up to `HEALTH_TIMEOUT`, default `30 s`).
4. Runs a smoke test verifying HTTP `200` and a non-empty JSON payload (`{"status":"Healthy","service":"ClinicApi"}`).
5. On success, updates `.deployed-<env>` and prints the one-command manual rollback command. On failure, prints the last 20 container log lines and immediately rolls back to the previous known-good version.

### Automated CI/CD Pipeline (`.github/workflows/release.yml`)
* **Trigger:** Exclusively on Git version tags (`push: tags: ['v*']`). **Never** triggered from pull requests or feature branches.
* **Artifact integrity:** `validate` verifies that the exact commit already has a tested, Trivy-scanned image digest in GHCR (`ghcr.io/jennywitzke/clinicapi:sha-<commit>`), built by `ClinicApi CI` on `main`.
* **Approval gate:** Both `promote-release` and `deploy-production` target the GitHub Environment **`production`**, which enforces:
  * **Required reviewers:** `jennywitzke` (manual approval required before any production release executes).
  * **Deployment branches and tags:** Restricted to `v*` tags only (`0` branches allowed).
* **Execution:** After approval, `promote-release` promotes the immutable digest to SemVer tags (`X.Y.Z`, `X.Y`, `X`, `latest`) and creates the GitHub Release; `deploy-production` then executes `./deploy.sh <version> prod` and verifies `GET /health`.

---

## 3. Rollback Procedure and Rehearsal

### Who Decides and Who Can Execute
* **Release / Go-No-Go & Rollback authority:** Repository maintainer (`jennywitzke`).
* **Automatic rollback:** Triggered unattended by `deploy.sh` whenever the health check or smoke test fails during deployment.
* **Manual rollback:** Executed by the maintainer via a single command pointing to the previous known-good version tag:

```bash
./deploy.sh <previous-version> prod
```

### Rehearsal Results (Performed Locally on 2026-12-08)
Both rollback paths were executed end-to-end against `ClinicApi` containers (`0.1.0`, `0.1.1`, and a deliberately broken `0.1.2-broken` image that never serves `/health`):

1. **Initial deploy & upgrade (`0.1.0` -> `0.1.1`):**
   * Both versions started cleanly and passed health + smoke checks (`[prod] SUCCESS: 0.1.1 is live and healthy on http://localhost:8080/health`).
2. **Broken release (`0.1.2-broken`) -> Automatic rollback to `0.1.1`:**
   * Command: `time IMAGE_REPO=clinicapi-local HEALTH_TIMEOUT=5 ./deploy.sh 0.1.2-broken prod`
   * Result: Verification failed after the 5 s timeout (`exit code 1`); `deploy.sh` automatically restarted `0.1.1` and confirmed `{"status":"Healthy","service":"ClinicApi"}`.
   * **Measured total duration:** **`8.54 s`** (`real 0m8.541s`, including the 5 s health-check timeout).
3. **Manual rollback (`0.1.1` -> `0.1.0`):**
   * Command: `time IMAGE_REPO=clinicapi-local ./deploy.sh 0.1.0 prod`
   * Result: Container replaced and verified healthy on `0.1.0` (`.deployed-prod` updated to `0.1.0`).
   * **Measured duration:** **`1.92 s`** (`real 0m1.916s`).

---

## 4. What to Watch After Deployment

Because a passing `/health` check does not catch subtle runtime regressions (as demonstrated by `2.2.0-flaky` and `2.3.0-flaky5` in Lab 9), the following signals are checked immediately after every release:

1. **Health & smoke endpoint (`GET /health`):** Confirm HTTP `200` and expected JSON body `{"status":"Healthy","service":"ClinicApi"}`.
2. **Application logs & container status:** Run `docker logs --tail 50 clinicapi-prod` and `docker ps` to verify there are no unhandled exceptions, crash loops, or unexpected restart counts.
3. **HTTP 5xx error rate on functional endpoints:** Exercise core API routes (auth / patient / appointment flows) and verify `0` server errors (`5xx`).
4. **Latency and container resource usage:** Check `docker stats --no-stream clinicapi-prod` for abnormal CPU or memory spikes compared to the previous release.
5. **Rollback trigger:** If any `5xx` errors, crash loops, or failed smoke checks appear within the post-deploy observation window, immediately execute `./deploy.sh <previous-version> prod`.
