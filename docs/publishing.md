# Publishing and Incident Runbook - ClinicApi

## 1. Consuming Channels
- **Development builds (`dev`):**
  ```bash
  docker pull ghcr.io/jennywitzke/clinicapi:0.1.0-dev.1
  ```
- **Release candidates (`rc` - staging / QA verification):**
  ```bash
  docker pull ghcr.io/jennywitzke/clinicapi:0.1.0-rc.1
  ```
- **Production releases (`release`):**
  ```bash
  docker pull ghcr.io/jennywitzke/clinicapi:0.1.0
  # Recommended for reproducible production deployments (pinned by digest):
  docker pull ghcr.io/jennywitzke/clinicapi@sha256:<DIGEST>
  ```

## 2. How to Revoke a Leaked Credential
If a Personal Access Token (PAT), deploy credential, or registry secret is leaked or suspected of compromise:
1. **Revoke immediately:** Open **GitHub -> Settings -> Developer settings -> Personal access tokens** (or the respective registry token settings) and revoke/delete the exposed token immediately.
2. **Rotate stored secrets:** Replace the secret under **Repository Settings -> Environments** (`test` / `production`) or **Settings -> Secrets and variables -> Actions** with a new least-privilege token.
3. **Audit access and activity:** Check **Packages -> clinicapi -> Package settings -> Manage Actions access**, GitHub Actions logs, and the security audit log for unauthorized pushes or pulls.
4. **Scrub git history if committed:** If a secret was committed, revoke it first, remove it from git history (`git filter-repo` or BFG), and force-push the cleaned branch.

## 3. How to Withdraw a Faulty Release
If a published release (`rc` or `release`) contains a critical bug or security regression:
1. **Halt active rollouts:** Cancel running workflows in **GitHub Actions** and reject any pending `production` deployment approvals.
2. **Roll back consumers to the last known good digest:** Re-deploy the previous stable version tag or immutable `sha256` digest from the last verified `main` build.
3. **Remove the faulty GitHub Release and tag:** Delete the release under **GitHub -> Releases**, remove the remote tag (`git push origin :refs/tags/<faulty-tag>`), and remove the broken tag from GHCR package versions if needed.
4. **Ship a forward fix:** Merge the fix into `main` via pull request, let CI build a new `:sha-<commit>` image, and tag a new patch or RC version (e.g., `v0.1.1-rc.1` -> `v0.1.1`) rather than re-tagging the broken version.
