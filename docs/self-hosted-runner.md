# Self-Hosted Deploy Runner (`ClinicApi`)

This document describes the self-hosted GitHub Actions runner used to deploy `ClinicApi` (`Applied-Devops---WS-26-27`) to the local `test` and `production` environments.

---

## 1. Architecture Decision: Which Jobs Run Where?

| Pipeline Job / Workflow | Runner | Justification |
| :--- | :--- | :--- |
| `version`, `build`, `unit`, `integration`, `image` (+ E2E), `publish` (`pipeline.yml`) | `ubuntu-latest` (GitHub-hosted) | Clean, ephemeral VM per run; runs in parallel; preinstalled .NET SDK and Docker Buildx; zero local maintenance; safe for pull requests. |
| `version`, `promote`, `GitHub Release` (`release.yml`) | `ubuntu-latest` (GitHub-hosted) | Stateless registry tagging and release bundle creation; no local host access required. |
| `deploy to test` (`main`) and `deploy to production` (`v*` tags via `deploy.yml`) | `["self-hosted", "deploy"]` (via `DEPLOY_RUNNER`) | Must reach the local host's Docker daemon, expose ports `8081` (`test`) and `8080` (`production`), verify `http://localhost:<port>/health`, and persist deployment records in `~/.deployments` for rollbacks. |
| `runner-maintenance.yml` (weekly cleanup) | `[self-hosted, deploy]` | Cleans unused Docker containers, images, and build cache directly on the deploy host. |

### Why Native Instead of Ephemeral Docker?

A **native runner installed as a `systemd` service** on WSL2 (`Ubuntu 24.04`) was chosen over an ephemeral Docker runner for two project-specific reasons:

1. **`localhost` health checks:** `deploy/deploy.sh` verifies deployments using `curl http://localhost:8081/health` (test) and `curl http://localhost:8080/health` (production). Inside a containerized runner using the host Docker socket, `localhost` points to the runner container itself rather than the host, causing health checks to fail and triggering rollbacks.
2. **Persistent rollback state:** `deploy/deploy.sh` stores the currently deployed version in `$HOME/.deployments/app-<env>`. An ephemeral container discards `$HOME` after every job, whereas the native runner preserves `~/.deployments` between runs.

---

## 2. Security Measures (Public Repository)

Because GitHub Free requires a **public** repository for environment deployment approvals (`production`), connecting a self-hosted runner introduces a risk that untrusted pull requests could execute arbitrary code on the host. This is mitigated by:

1. **Fork PR Approval Gate:** Enabled **Settings → Actions → General → Fork pull request workflows from outside collaborators → Require approval for all outside collaborators** *before* bringing the runner online.
2. **Strict Trigger Isolation:** All pull-request jobs run exclusively on `ubuntu-latest`. The self-hosted runner is only targeted by `deploy.yml`, which triggers solely on merged commits to `main` (protected by PR + 3 required status checks) and pushed `v*` release tags.
3. **No Stored PAT:** The native runner uses a one-time registration token (1-hour lifetime) during setup and stores its own scoped credentials locally; no personal access token is required.

---

## 3. Runner Configuration & Provided Tools

* **Host Environment:** Windows WSL2 (`Ubuntu 24.04`, `systemd` enabled)
* **Runner Name:** `clinicapi-deploy-runner`
* **Runner Version:** `2.338.2`
* **Labels:** `self-hosted`, `Linux`, `X64` (default), `deploy` (custom)
* **Repository Variable:** `DEPLOY_RUNNER=["self-hosted","deploy"]`
* **Systemd Service:** `actions.runner.jennywitzke-Applied-Devops---WS-26-27.clinicapi-deploy-runner.service`

### Tools Installed on the Host

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| `docker` | `29.9.2` | Pulling images from `ghcr.io` and running app containers |
| `docker compose` | `v5.6.1` | Managing `app-test` (port `8081`) and `app-production` (port `8080`) stacks |
| `curl` | `8.5.0` | Health checks against `http://localhost:8081/health` and `:8080/health` |
| `git` / `bash` | Ubuntu 24.04 default | Repository checkout and execution of `deploy/deploy.sh` |

---

## 4. Installation (Exact Commands)

### Prerequisites & Binary Setup

```bash
mkdir -p ~/actions-runner && cd ~/actions-runner
# Download latest Linux x64 runner release and verify SHA-256 checksum from
# Settings -> Actions -> Runners -> New self-hosted runner
curl -o actions-runner-linux-x64-<version>.tar.gz -L \
  https://github.com/actions/runner/releases/download/v<version>/actions-runner-linux-x64-<version>.tar.gz
echo "<sha256>  actions-runner-linux-x64-<version>.tar.gz" | shasum -a 256 -c
tar xzf ./actions-runner-linux-x64-<version>.tar.gz
sudo ./bin/installdependencies.sh
```

### Registering the Runner & Installing as a Service

```bash
cd ~/actions-runner
TOKEN="$(gh api -X POST "repos/jennywitzke/Applied-Devops---WS-26-27/actions/runners/registration-token" --jq .token)"
./config.sh --url "https://github.com/jennywitzke/Applied-Devops---WS-26-27" \
  --token "$TOKEN" \
  --name "clinicapi-deploy-runner" \
  --labels "deploy" \
  --unattended --replace

sudo ./svc.sh install
sudo ./svc.sh start
sudo ./svc.sh status
```

### Pointing the Pipeline to the Runner

```bash
gh variable set DEPLOY_RUNNER --body '["self-hosted","deploy"]'
```

### Verified Lifecycle Runs

* **Test deployment (`main`):** Pipeline run `#50284183272` deployed `ghcr.io/jennywitzke/clinicapi:0.2.0-dev.3` to `app-test-app-1` on port `8081` (`HTTP/1.1 200 OK`, `~/.deployments/app-test` = `0.2.0-dev.3`).
* **Production deployment (`v0.2.1` with manual approval):** Release run `#50285534752` deployed `ghcr.io/jennywitzke/clinicapi:0.2.1` to `app-production-app-1` on port `8080` (`HTTP/1.1 200 OK`, `~/.deployments/app-production` = `0.2.1`).

---

## 5. Operations: Monitor, Restart, Update, Maintain, Remove

### Check Status & Logs

```bash
gh api "repos/jennywitzke/Applied-Devops---WS-26-27/actions/runners" \
  --jq '.runners[] | {name, status, busy, labels: [.labels[].name]}'
sudo ~/actions-runner/svc.sh status
journalctl -u "actions.runner.*" -n 30 --no-pager
```

### Restart the Runner

```bash
cd ~/actions-runner
sudo ./svc.sh stop
sudo ./svc.sh start
```

*(If `PATH` or environment variables changed on the host, run `./env.sh` as the runner user before restarting the service so `.path` and `.env` are updated.)*

### Update the Runner

Because this is a native runner without `--disableupdate`, GitHub automatically updates the runner binary in `~/actions-runner` when a newer version is required. To update manually, stop the service, extract the newer release archive into `~/actions-runner`, run `sudo ./bin/installdependencies.sh` if needed, and start the service again.

### Automated Disk Maintenance

`.github/workflows/runner-maintenance.yml` runs every Sunday at `03:00 UTC` (and via `workflow_dispatch`) on `[self-hosted, deploy]`. It logs `df -h .` and `docker system df` before and after pruning unused containers, images, and build cache older than 72 hours.

### Clean Removal

```bash
cd ~/actions-runner
sudo ./svc.sh stop
sudo ./svc.sh uninstall
REMOVE_TOKEN="$(gh api -X POST "repos/jennywitzke/Applied-Devops---WS-26-27/actions/runners/remove-token" --jq .token)"
./config.sh remove --token "$REMOVE_TOKEN"
# Reset deployment target back to GitHub-hosted if needed:
gh variable set DEPLOY_RUNNER --body '"ubuntu-latest"'
```

---

## 6. Problems Encountered & Solutions

| Problem | Symptom | Cause | Fix |
| :--- | :--- | :--- | :--- |
| Public repo vs. self-hosted runner security | Lab 10 requires a public repo for `production` approvals, but public repos expose self-hosted runners to untrusted fork PRs. | Anyone could open a PR modifying a workflow to run arbitrary commands on the host. | Enabled **Require approval for all outside collaborators** under *Settings → Actions → General*, and restricted `deploy.yml` to `main` and `v*` tags while keeping all PR jobs on `ubuntu-latest`. |
| Branch protection blocked direct push | `remote: error: GH013: Repository rule violations found for refs/heads/main` (`Changes must be made through a pull request` / `3 of 3 required status checks`). | Branch protection rules on `main` disallow direct pushes, even for workflow additions. | Moved the commit onto a feature branch (`feat/runner-maintenance`), reset local `main` to `origin/main`, opened PR `#53`, waited for all 3 required checks on `ubuntu-latest`, and merged. |
| `localhost` health check & rollback state | On a containerized runner, `curl http://localhost:8081/health` checks the runner container instead of the host, and `$HOME/.deployments` is lost after ephemeral runs. | Host Docker socket publishes ports on the host, while the container has its own network namespace and ephemeral `$HOME`. | Installed a **native** runner as a `systemd` service on WSL2 so `localhost` resolves to the host and `~/.deployments` persists across deployments. |
| Static runner `PATH` vs. shell `PATH` | Tools added to the interactive shell later are not found by workflow jobs (`command not found`). | `config.sh` captures `PATH` once into `~/actions-runner/.path`; the service does not source `.bashrc`. | Verified required tools (`docker`, `curl`, `git`) are in `.path`; whenever host `PATH` changes, run `./env.sh` and restart the service via `sudo ./svc.sh stop && sudo ./svc.sh start`. |