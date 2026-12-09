# hello-server

A small Python (Flask) web service with a complete **CI/CD + GitOps** path around it:
tests → lint & security scans → container image → Helm chart → GitOps repo → Argo CD → Kubernetes.

This is the **code repo** of my End-to-End DevOps project.

| Repo | What's inside |
|---|---|
| **hello-server** (this repo) | App, tests, Dockerfile, Helm chart, Jenkinsfile |
| [hello-server-gitops](https://github.com/sasha1320/hello-server-gitops) | Rendered Kubernetes manifests per environment + Argo CD ApplicationSet |
| [builder-terraform](https://github.com/sasha1320/builder-terraform) | Terraform for the EC2 "builder" instance |
| Docker Hub: `per13/hello-server` | Images built by the pipeline (one tag per build) |

---

## The whole flow

```mermaid
flowchart LR
    Dev([git push to dev]) --> J

    subgraph J [Jenkins in Kubernetes · temporary agent pod]
        direction TB
        C[Checkout] --> T[Install tools]
        T --> P{{Lint ∥ Security}}
        P --> U[Unit tests]
        U --> B[Build & Push<br/>Kaniko]
        B --> H[helm template]
        H --> G[Update GitOps repo]
    end

    B -->|per13/hello-server:BUILD| Hub[(Docker Hub)]
    G -->|commit systems/hr/dev/hello-server.yaml| Repo[(hello-server-gitops)]
    Repo --> Argo[Argo CD]
    Argo -->|sync| K8s[Namespace hr-dev]
    Hub -.->|image pull| K8s
```

1. I merge a change into the `dev` branch.
2. Jenkins notices the new commit (it checks every 2 minutes) and starts a build.
3. The code is checked, tested, built into an image and pushed to Docker Hub with the build number as the tag.
4. Jenkins renders the Helm chart for **dev** with that tag and commits the result to the GitOps repo.
5. Argo CD sees the commit and updates the `hr-dev` namespace.
6. The page shows `Version: <build number>`, so I can see exactly which build is running.

---

## The app

| Route | Returns |
|---|---|
| `GET /` | A greeting, the **pod name** and the **app version** |
| `GET /health` | `{"status": "ok", "port": 5001, "version": "..."}`, used by Kubernetes probes and the Docker HEALTHCHECK |

Example answer of `/`:

```
Hello! The server is running.
Pod: hello-server-7c9d8f6b5-x2k4p
Version: 12
```

Settings come from environment variables:

| Variable | Default | Set by |
|---|---|---|
| `PORT` | `5001` | Dockerfile, then the Helm ConfigMap |
| `APP_VERSION` | `dev` | `--build-arg APP_VERSION=<build number>` in the pipeline |
| `APP_ENV` | — | Helm ConfigMap (`dev` / `qa` / `prd`) |

### Run locally

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements-dev.txt
python app.py                          # http://localhost:5001
python -m pytest -v                    # unit tests
flake8 app.py tests && bandit -r app.py
```

---

## Docker

**Multi-stage** `Dockerfile`:

```mermaid
flowchart LR
    A[Stage 1: builder<br/>python:3.12-slim<br/>pip install] -->|only installed packages| B[Stage 2: runtime<br/>python:3.12-slim<br/>app.py + packages]
```

- The final image has no build leftovers, only the packages and `app.py`.
- Runs as a **non-root** user with a numeric UID (`USER 10001`), so Kubernetes can check `runAsNonRoot`.
- `HEALTHCHECK` calls `/health` every 30 seconds.
- The version is baked in with `--build-arg APP_VERSION=...`.
- `.dockerignore` keeps tests, the chart, the Jenkinsfile and git files out of the image.

```bash
docker build --build-arg APP_VERSION=local -t per13/hello-server:local .
docker run -d --name hs -p 5001:5001 per13/hello-server:local
curl http://localhost:5001/health
docker rm -f hs
```

---

## Helm chart (`helmchart/`)

```
helmchart/
├── Chart.yaml
├── values.yaml          # defaults
├── values-dev.yaml      # 1 replica, Ingress host hello-dev.local
├── values-qa.yaml       # 2 replicas, Ingress host hello-qa.local
├── values-prd.yaml      # 3 replicas, bigger CPU/memory, Ingress host hello.local
└── templates/
    ├── _helpers.tpl     # names from .Release.Name / .Chart.Name, selector labels
    ├── configmap.yaml   # PORT (from containerPort) + config values
    ├── deployment.yaml
    ├── service.yaml
    ├── ingress.yaml     # created only when ingress.enabled = true
    └── NOTES.txt
```

Design choices:

- **Nothing hard-coded**: names come from `.Release.Name` and `.Chart.Name`, everything else from values. `helm template hello-server ...` gives resources named `hello-server`.
- **One port, one place**: `containerPort` in values feeds the ConfigMap (`PORT` env for the app), the container port, both probes and the Service `targetPort`. They can't drift apart.
- **ConfigMap + `envFrom`**: changing a setting is a values change, not a new image. A `checksum/config` annotation restarts the pods when the ConfigMap changes.
- **Probes**: readiness (send traffic only when ready) and liveness (restart if stuck), both on `/health`.
- **Security**: `runAsNonRoot: true`, `runAsUser: 10001`.
- **Resources**: requests and limits per environment.

```bash
helm lint helmchart -f helmchart/values-dev.yaml
helm template hello-server helmchart -f helmchart/values-dev.yaml --set image.tag=12
```

### Environments

| | dev | qa | prd |
|---|---|---|---|
| Replicas | 1 | 2 | 3 |
| CPU request / limit | 50m / 200m | 50m / 200m | 100m / 500m |
| Memory request / limit | 64Mi / 128Mi | 64Mi / 128Mi | 128Mi / 256Mi |
| Ingress host | hello-dev.local | hello-qa.local | hello.local |
| Namespace | hr-dev | hr-qa | hr-prd |
| Image tag updated by | Jenkins, every build | me, by Pull Request | me, by Pull Request |

---

## CI/CD: Jenkins pipeline (`Jenkinsfile`)

Jenkins runs **inside Kubernetes** (installed with Helm, as in the course lab). Each build gets a **temporary agent pod** with one container per tool, and the pod is deleted after the build.

| Stage | Container | What it does |
|---|---|---|
| Checkout | jnlp | Clones this repo (`dev` branch) |
| Install tools | python | `pip install -r requirements-dev.txt` |
| **Lint** ∥ **Security** | python, hadolint ∥ python, trivy | Lint: `flake8`, `hadolint` (Dockerfile). Security: `bandit` (code), `trivy fs` (HIGH/CRITICAL CVEs in dependencies) |
| Unit tests | python | `pytest -v` |
| Build & Push | kaniko | Builds the image **without a Docker daemon** and pushes `per13/hello-server:<BUILD_NUMBER>` and `:latest` |
| Render Helm chart | helm | Clones the GitOps repo (`main`), runs `helm template` with `values-dev.yaml` and the new tag |
| Update GitOps | jnlp | Commits `systems/hr/dev/hello-server.yaml` and pushes. Skips the push if nothing changed |

```mermaid
flowchart LR
    A[Checkout] --> B[Install tools]
    B --> L1[flake8] --> L2[hadolint]
    B --> S1[bandit] --> S2[trivy]
    L2 --> D[Unit tests]
    S2 --> D
    D --> E[Kaniko build & push]
    E --> F[helm template]
    F --> G[push to GitOps]
```

### Jenkins setup

| What | Where | Name |
|---|---|---|
| Docker Hub login for Kaniko | Kubernetes **Secret** (namespace of Jenkins), mounted at `/kaniko/.docker` | `docker-cred` |
| GitHub token for the GitOps push | Jenkins **Credentials** (username + token) | `github-credentials` |
| Pipeline job | Pipeline from SCM → this repo → branch `*/dev` → `Jenkinsfile` | `hello-server` |
| Trigger | `pollSCM('H/2 * * * *')` in the Jenkinsfile | — |

Notes:
- The Docker Hub token is in a **Secret**, not a ConfigMap: ConfigMaps are for plain settings and are readable by anyone with access to the namespace.
- No password or token is written in this repo.
- Polling instead of a webhook: GitHub cannot reach a minikube cluster running on my laptop.
- The pipeline pushes straight to `main` of the GitOps repo. This is the one intended exception to the PR rule: CI only changes the dev manifest; qa and prd are changed by humans through Pull Requests.

---

## GitOps & Argo CD

The GitOps repo holds **plain manifests** (the output of `helm template`), one file per app per environment:

```
hello-server-gitops/
├── ApplicationSet/systems-manifests.yaml
└── systems/
    └── hr/                       # department
        ├── dev/hello-server.yaml # updated by Jenkins
        ├── qa/hello-server.yaml  # promoted by PR
        └── prd/hello-server.yaml # promoted by PR
```

One **ApplicationSet** with a Git **files** generator creates an Argo CD Application for every file:
`systems/hr/dev/hello-server.yaml` → Application `hr-dev-hello-server` → namespace `hr-dev`.
Sync is automated with `prune` and `selfHeal`, so the cluster always matches Git.

**Promotion** to qa / prd: render with `values-qa.yaml` / `values-prd.yaml` and a tag that already works in dev, then open a PR in the GitOps repo.

---

## Git flow

```mermaid
gitGraph
    commit id: "main"
    branch dev
    checkout dev
    branch feature/helm-chart
    commit id: "chart"
    checkout dev
    merge feature/helm-chart
    branch feature/jenkinsfile
    commit id: "pipeline"
    checkout dev
    merge feature/jenkinsfile
    checkout main
    merge dev id: "release"
```

- Work happens in `feature/*` branches, merged into `dev` with a Pull Request.
- `dev` goes to `main` with a Pull Request when a stage is finished.
- The default branch is `dev`, so new PRs target it automatically.
- The first two commits went straight to `main`, before branches were set up.

---

## Problems I hit and how I fixed them

| Symptom | Cause | Fix |
|---|---|---|
| `bandit` "crashed" silently on my laptop | Old bandit can't parse Python 3.14 | Updated to bandit 1.9.4 (and checked the exit code) |
| Pods in `CreateContainerConfigError` | `runAsNonRoot` + image user given by name (`appuser`), Kubernetes can't verify it | Numeric user: `USER 10001` and `runAsUser: 10001` |
| Kaniko `401 Unauthorized` | Token saved twice in the Secret (pasted twice) | Re-created the Secret and checked the token length before saving |
| GitOps push `rejected (non-fast-forward)` | Default branch became `dev`, so `git clone` took `dev` while pushing to `main` | `git clone --branch main` |
| Service and probes hit the wrong port | Port changed in the Dockerfile but not in the chart | Port now comes from one value through a ConfigMap |
| Argo CD shows `Progressing` | Ingress had no controller, so no address | `minikube addons enable ingress` |

---

## Status

| Part | Status |
|---|---|
| App, unit tests | ✅ |
| Multi-stage, non-root Dockerfile | ✅ |
| Helm chart: ConfigMap, Ingress, values per environment | ✅ |
| Jenkins pipeline: lint ∥ security, tests, Kaniko, GitOps update | ✅ |
| GitOps repo + ApplicationSet (files generator), dev / qa / prd | ✅ |
| Terraform for the builder EC2 | ✅ code, ⏳ `apply` waits for AWS account verification |
| Azure DevOps pipeline (bonus) | ❌ not done |
| Jenkins shared library (optional) | ❌ not done |
| Extra apps through Argo CD (bonus) | ❌ not done |
