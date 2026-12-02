# Lab 8 Report: Publishing Artifacts — Registries, Versioning, and Security

**Course:** Applied DevOps (2026/2027)  
**Repositories:**
- [`testing-demo`](https://github.com/jennywitzke/testing-demo) (LendIt container pipeline & digest promotion)
- [`publish-demo`](https://github.com/jennywitzke/publish-demo) (NuGet, Maven, and npm multi-channel publishing)
- [`Applied-Devops---WS-26-27`](https://github.com/jennywitzke/Applied-Devops---WS-26-27) (`ClinicApi` production release pipeline)

---

## Task 1: Versioning Strategy and Automatic Version Derivation

### 1.1 `version.sh` Verification (All Four Cases)

`.github/scripts/version.sh` was added with the executable bit tracked in Git (`git update-index --chmod=+x`) and tested locally across all four required scenarios (`dev`, `rc`, `release`, and an invalid tag `v1.1` rejected with exit code `1`):

<img width="763" height="803" alt="image" src="https://github.com/user-attachments/assets/7c5c871c-f5db-46ae-8af7-7b2756bacdcf" />


### 1.2 Questions & Answers

1. **Why must a `release` version be immutable, and what could go wrong if someone could re-publish `1.1.0` with different content?**  
   A release version is the contract between producer and consumer. If `1.1.0` could be overwritten after publication, builds and deployments would lose reproducibility ("works on my machine" vs. production drift), client lockfiles and caches (`package-lock.json`, `packages.lock.json`, local Maven/Docker caches) would fail checksum verification or serve inconsistent bytes across nodes, and an accidental push or compromised token could silently replace trusted production code with broken or malicious artifacts.

2. **Why is the `latest` tag a bad choice for a deployment manifest? Give a concrete failure scenario.**  
   `latest` is a mutable floating tag whose target changes whenever a new release is pushed.  
   *Concrete scenario:* A Kubernetes deployment runs `image: lendit:latest` stably for a month. At 3:00 AM, a pod crashes or scales up, pulls `latest`, and silently receives a newly pushed release containing breaking API changes or a bug—even though nobody modified the deployment manifest or triggered a deployment. Pinning exact versions (`1.1.0`) or immutable digests (`@sha256:...`) prevents unexpected runtime changes.

3. **Why does `1.1.0-rc.1` sort *before* `1.1.0`, and why does that matter for NuGet and npm consumers?**  
   Under Semantic Versioning 2.0.0 (`1.1.0-dev.2 < 1.1.0-dev.10 < 1.1.0-rc.1 < 1.1.0`), pre-release suffixes denote unstable builds *leading up to* the target release. Package managers like NuGet and npm rely on this ordering to hide pre-releases by default (`dotnet add package` and `npm install <pkg>` only resolve stable versions unless `--prerelease` or an explicit tag/version is requested). If pre-releases sorted after `1.1.0`, standard consumers would automatically pull unfinished release candidates into production.

4. **What is the weakness of `version.sh` after tagging `v1.3.0-rc.1` (before `v1.3.0` is released), and how do `MinVer` or `semantic-release` handle it?**  
   In `version.sh`, `LAST="${LAST%%-*}"` strips `-rc.1` from `v1.3.0-rc.1` to get `1.3.0` and immediately increments `MINOR + 1`, producing `1.4.0-dev.N` even though `1.3.0` has not yet been released.  
   - **MinVer / GitVersion** understand SemVer pre-release precedence and continue counting pre-release builds toward `1.3.0` (e.g., `1.3.0-alpha.0.N` or `1.3.0-rc.1.N`) until `v1.3.0` is actually tagged.  
   - **semantic-release / release-please** inspect Conventional Commit messages (`fix:`, `feat:`, `BREAKING CHANGE:`) since the last non-pre-release tag to compute the exact next `PATCH`, `MINOR`, or `MAJOR` version automatically.

---

## Task 2: Publishing Docker Images — Test and Production

### 2.1 Credential Storage & Access Control Check

- Running `cat ~/.docker/config.json` after `docker login ghcr.io` shows that credentials are stored in `~/.docker/config.json`. On Linux without a credential helper, the `auth` field is merely **Base64-encoded** (`username:token`), not encrypted—anyone with read access to that file obtains the plaintext PAT. On Windows/macOS with Docker Desktop, `credsStore` delegates storage to the OS credential manager (Windows Credential Manager / macOS Keychain).
- After running `docker logout ghcr.io`, pulling the private `dev` image fails with `unauthorized`, confirming registry access control.

<img width="858" height="466" alt="image" src="https://github.com/user-attachments/assets/e526317f-2287-4f78-9a7e-bb7ab8b5e3fa" />


### 2.2 Digest Promotion (`dev` → `rc` → `release`) & Pipeline Safeguards

Using `docker buildx imagetools create`, the exact image built and tested on `main` (`:sha-<commit>`) was promoted across `1.1.0-dev.1`, `1.1.0-rc.1`, `1.1.0`, `1.1`, and `latest` with an identical `sha256` manifest digest, approved through the `production` environment gate, and mirrored to Docker Hub:

<img width="875" height="386" alt="image" src="https://github.com/user-attachments/assets/d9cfcda7-2cc6-4387-aab1-34af5083f726" />

<img width="638" height="414" alt="image" src="https://github.com/user-attachments/assets/503772e4-6c11-4ec2-a845-4ad9d9593f6e" />


<img width="755" height="434" alt="image" src="https://github.com/user-attachments/assets/4530da6f-654b-43bd-9128-e8db8ec7648b" />


### 2.3 Security Scan Before Publishing (Trivy Comparison)

Before pushing `:sha-<commit>` to GHCR, the `e2e` job runs Trivy (`aquasec/trivy:0.58.1`) with `--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1` so fixable severe vulnerabilities block publication.

| Image Variant (from Lab 6/7) | Base Image | Disk Size | Attack Surface & Trivy Findings |
| :--- | :--- | :--- | :--- |
| **Naive image (`Dockerfile.naive`)** | `mcr.microsoft.com/dotnet/sdk:10.0` | `1.31 GB` | Ships full .NET SDK, compilers (`csc`), MSBuild, and NuGet CLI; exposes significantly more OS and SDK packages to CVEs |
| **Multi-stage runtime image** | `mcr.microsoft.com/dotnet/aspnet:10.0` (non-root `UID 1654`) | `343 MB` | Discards all SDK/build tools; passes `--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1` with **0 fixable HIGH/CRITICAL vulnerabilities** |

### 2.4 Questions & Answers

1. **Why does `release.yml` not build the image? What guarantee does this give you, and what does it cost?**  
   *Guarantee ("Build once, promote many times"):* The artifact deployed to production is byte-for-byte identical (`sha256` digest) to the image that passed unit, integration, E2E, and Trivy security checks—eliminating drift from updated base images or dependencies.  
   *Cost & workaround:* Any version string baked into the binary or OCI image labels during the `main` build still reflects the `dev` version (`1.1.0-dev.N`) rather than `1.1.0`. In production systems, this is handled by injecting version metadata at runtime via environment variables/configuration or attaching external OCI annotations/attestations rather than recompiling the binary.

2. **Why is `docker buildx imagetools create` better than `docker pull` + `docker tag` + `docker push` inside the same registry?**  
   `imagetools create` manipulates manifest pointers directly on the registry server without downloading or re-uploading layers. It completes in seconds and guarantees the exact same manifest list and `sha256` digest, whereas pulling and re-pushing can strip multi-architecture manifests or alter layer compression and digests.

3. **Which secrets exist in your pipeline, where is each stored, and which jobs can read it?**  
   - `GITHUB_TOKEN`: Ephemeral token generated per workflow run by GitHub; scoped per job via explicit `permissions:` (`packages: write` in `publish-test` and `promote-ghcr`; `contents: write` in `github-release`).
   - `DOCKERHUB_TOKEN` (and `DOCKERHUB_USERNAME` variable): Stored as an **Environment Secret** (and Environment Variable) inside the `production` GitHub Environment. Only `publish-dockerhub` (`environment: production`) can read it, and only after required reviewer approval on a `v*` tag.

4. **What would an attacker with write access to a *feature branch* be able to do in this setup, and what would they not be able to do? Which setting prevents it?**  
   - *Can do:* Push commits to the feature branch, open a PR, and run PR test workflows (`unit`, `integration`, `e2e`).  
   - *Cannot do:* Push images to GHCR (`if: github.event_name != 'pull_request'` and `publish-test` gated on `refs/heads/main`), trigger `release.yml` (`on: push: tags: ["v*"]`), or access `DOCKERHUB_TOKEN`.  
   - *Prevented by:* Branch protection on `main`, job `if:` branch conditions, and the `production` environment's **Required reviewers** plus **Deployment branches and tags (`v*` only)** rules.

5. **What is the risk of floating tags (`1`, `1.1`, `latest`), and why are exact versions still available?**  
   Floating tags are mutable and break deterministic deployments or rollbacks if a newly pushed patch introduces a regression. Exact versions (`1.1.0`) and immutable digests (`@sha256:...`) remain published alongside floating tags so production workloads can pin an exact, reproducible release while humans or non-critical environments can use `1.1` or `latest` for convenience.

---

## Task 3: Publishing Native Packages (NuGet, Maven, npm)

All three libraries in `publish-demo` (`LendIt.Pricing` for NuGet, `lendit-pricing` for Maven, and `@jennywitzke/lendit-pricing` for npm) were automatically published across `dev`, `rc`, and `release` channels via `.github/workflows/publish-packages.yml` and verified in consumer projects:


### 3.1 Questions & Answers

1. **Why are packages rebuilt for each version while Docker images are promoted? Which fields contain the version, and where does the pipeline set them?**  
   Unlike Docker images (where tags live externally in the registry manifest while layers remain unchanged), native package archives embed their version number **inside** the packaged archive itself. Therefore, each channel requires packaging with the target version:
   - **NuGet:** `<Version>` in `LendIt.Pricing.csproj` (`LendIt.Pricing.nuspec` inside `.nupkg`), set via `dotnet pack -p:Version="$VERSION"`.
   - **Maven:** `<version>` in `pom.xml` (and `META-INF/maven/.../pom.properties` inside `.jar`), set via `./mvnw versions:set -DnewVersion="$VERSION"`.
   - **npm:** `"version"` in `package.json` inside the `.tgz` tarball, set via `npm version "$VERSION" --no-git-tag-version`.

2. **How do consumers *opt in* to test versions in NuGet, Maven, and npm? Which has the most dangerous default, and why?**  
   - **NuGet:** Pass `--prerelease` (or `--version 1.1.0-dev.N`) to `dotnet add package`.
   - **Maven:** Declare the exact `<version>1.1.0-dev.N</version>` in `pom.xml`.
   - **npm:** Install via dist-tag (`npm install @jennywitzke/lendit-pricing@dev` or `@next`).
   - **Most dangerous default:** **npm**, because running `npm publish` without `--tag` defaults to `latest`, immediately exposing an unfinished dev/pre-release build to everyone running `npm install @jennywitzke/lendit-pricing`.

3. **Why does GitHub Packages require authentication even to read a public Maven/NuGet/npm package? What is the cost for open-source consumers, and which public registry would you use instead?**  
   GitHub Packages enforces token authentication (`read:packages`) on its Maven, NuGet, and npm registries for rate limiting, audit logging, and unified GitHub permission enforcement.  
   - *Cost for open-source consumers:* Anonymous users cannot install packages out of the box; every developer and CI runner must configure a GitHub PAT in `nuget.config`, `~/.m2/settings.xml`, or `.npmrc`.  
   - *Public alternatives:* **nuget.org** (.NET), **Maven Central** (Java), and **npmjs.com** (npm), all of which support anonymous downloads.

4. **What does `files` in `package.json` protect against?**  
   `"files": ["index.js", "README.md"]` defines a strict allowlist of files included in the published npm tarball. Without it, `npm publish` bundles nearly everything in the directory, risking accidental publication of `.npmrc` auth tokens, `.env` secrets, test suites, or internal scripts.

5. **What is *dependency confusion*, and which setting prevents it in NuGet and npm?**  
   Dependency confusion occurs when a package manager checks both a private registry and a public registry, allowing an attacker to publish a malicious package with the same internal name (and a higher version) on the public registry so the resolver installs the public one instead.  
   - **NuGet prevention:** `<packageSourceMapping>` in `nuget.config` (mapping `LendIt.*` exclusively to `github` and `*` to `nuget.org`).  
   - **npm prevention:** Using an organization/user scope (`@jennywitzke/*`) mapped exclusively to the private registry in `.npmrc` (and disabling public upstream proxying for `@jennywitzke/*` on self-hosted registries).

---

## Task 4: Self-Hosted Registries and Security

### 4.1 Container Registry (`registry:3` with TLS and `htpasswd`)

1. **Insecure baseline (`localhost:5000`):** Without TLS or authentication, any client reaching port `5000` could enumerate `/v2/_catalog`, pull images, and overwrite existing tags in plaintext.
2. **Secured registry (`localhost:5443`):** Configured with a self-signed X.509 certificate (`certs/registry.crt`) and bcrypt `htpasswd` credentials for `ci` and `deployer`. Unauthenticated pushes were rejected (`no basic auth credentials`), while `ci` could push and `deployer` could pull.
3. **Authorization gap experiment:** Logging in as `deployer` and running `docker push localhost:5443/demo/alpine:2.0` **succeeded**.

<img width="889" height="703" alt="image" src="https://github.com/user-attachments/assets/f4373a6d-c3d9-4769-8cc0-a5440d1fe2b2" />

<img width="869" height="836" alt="image" src="https://github.com/user-attachments/assets/16fac4af-aa4d-4cde-a85c-a37401555f7b" />

### 4.2 Verdaccio Self-Hosted npm Registry (`localhost:4873`)

- Published `@jennywitzke/lendit-pricing@1.0.0-rc.1` under dist-tag `next`, promoted it to `latest` via `npm dist-tag add`, locked user registration (`max_users: -1`), and verified dependency-confusion protection: querying `npm view @jennywitzke/does-not-exist --registry http://localhost:4873` returned `404` locally because `'@jennywitzke/*'` has no `proxy: npmjs` uplink.

### 4.3 Questions & Answers

1. **Why is `htpasswd` (`deployer` being able to push) a problem for a production server that holds the credentials of `deploy-user`?**  
   `htpasswd` provides **authentication** (verifying identity) but **no authorization** (role-based permissions). Every authenticated user has full read/write permissions across all repositories. If a production host storing `deploy-user` credentials is compromised, an attacker can push malicious images over existing tags in the registry and compromise every other server pulling from it.

2. **What are three ways to get real authorization?**  
   1. A **token authentication service** (`REGISTRY_AUTH=token`) issuing short-lived JWTs scoped to specific repositories and actions (`pull` vs. `push`).  
   2. A **reverse proxy** (such as Nginx or Caddy) enforcing HTTP method restrictions (`GET`/`HEAD` only for `deployer`, `POST`/`PUT`/`PATCH`/`DELETE` for `ci`).  
   3. A registry with native RBAC and robot accounts such as **Harbor**, **Sonatype Nexus**, **JFrog Artifactory**, or **GitLab Container Registry**.

3. **Pipeline steps for `registry.example.com/lendit/dotnet` & why a self-hosted runner must never run workflows from pull requests of public repositories:**  
   ```yaml
   - uses: docker/login-action@v3
     with:
       registry: registry.example.com
       username: ${{ secrets.REGISTRY_USER }}
       password: ${{ secrets.REGISTRY_PASSWORD }}

   - name: Push tested image to self-hosted registry
     run: |
       docker tag "$IMAGE:$GITHUB_SHA" "[registry.example.com/lendit/dotnet:$VERSION](https://registry.example.com/lendit/dotnet:$VERSION)"
       docker push "[registry.example.com/lendit/dotnet:$VERSION](https://registry.example.com/lendit/dotnet:$VERSION)"
