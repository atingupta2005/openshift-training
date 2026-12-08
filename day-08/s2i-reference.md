# S2I BuildConfig Reference (`s2i.yaml` vs `Dockerfile`)

The lab [s2i.yaml](./s2i.yaml) keeps options minimal so builds run quickly. In real projects, a `BuildConfig` can also handle Git branches, monorepo subfolders, private repo Secrets, build caching, tests, and automatic rebuilds.

## Realistic `s2i.yaml` Example

```yaml
apiVersion: build.openshift.io/v1
kind: BuildConfig
metadata:
  name: orders-api
spec:
  # Queue builds one at a time instead of running overlapping builds
  runPolicy: Serial

  # Source repo, branch, subfolder, and private Git credentials
  source:
    type: Git
    git:
      uri: https://github.com/my-org/monorepo.git
      ref: main                  # Branch, tag, or commit SHA
    contextDir: services/orders  # Build only this subfolder in a monorepo
    sourceSecret:
      name: git-ssh-key          # Secret for a private Git repository

  # S2I builder settings (no Dockerfile needed)
  strategy:
    type: Source
    sourceStrategy:
      from:
        kind: ImageStreamTag
        namespace: openshift
        name: nodejs:22-ubi9     # Cluster-managed builder ImageStream
      incremental: true          # Reuse cached dependencies (node_modules)
      env:                       # Build-time environment variables (like ENV/ARG)
      - name: NPM_CONFIG_REGISTRY
        value: https://npm.internal.corp/
      - name: NODE_ENV
        value: production

  # Run unit tests inside the built image before pushing to the registry
  postCommit:
    script: npm test

  # Target ImageStreamTag in the internal registry
  output:
    to:
      kind: ImageStreamTag
      name: orders-api:latest

  # Auto-trigger builds on config edits, base-image patches, or Git webhooks
  triggers:
  - type: ConfigChange
  - type: ImageChange
  - type: GitHub
    github:
      secretReference:
        name: github-webhook-secret

  # CPU and memory limits for the temporary Build Pod
  resources:
    requests:
      cpu: 200m
      memory: 512Mi
    limits:
      cpu: "1"
      memory: 1Gi

  successfulBuildsHistoryLimit: 3
  failedBuildsHistoryLimit: 3
```

## `s2i.yaml` vs `Dockerfile`

A `BuildConfig` combines **CI pipeline settings** (Git cloning, triggers, secrets, tests, push target) with the **build step**, while a `Dockerfile` only defines the image layers:

| Need | In `s2i.yaml` (`BuildConfig`) | With a `Dockerfile` |
|---|---|---|
| **Runtime & dependencies** | Builder (`nodejs:22-ubi9`) runs `npm install` automatically | You write `FROM`, `COPY package*.json`, `RUN npm ci` |
| **Git branch / subfolder** | `source.git.ref` + `contextDir` + `sourceSecret` | Handled outside by CI (`git clone`) |
| **Build-time variables** | `strategy.sourceStrategy.env` | `ARG` / `ENV` inside `Dockerfile` |
| **Tests before push** | `postCommit.script` | Multi-stage `Dockerfile` or CI step |
| **Auto-rebuild on base patch** | `triggers` (`ImageChange`) | Re-run CI pipeline manually |
| **Custom OS packages / configs** | Use a `Dockerfile` build instead | `RUN dnf install -y ...`, `COPY ...` |

For that same `orders-api` Node.js app, S2I avoids maintaining this `Dockerfile` in every repository:

```dockerfile
FROM registry.access.redhat.com/ubi9/nodejs-22:latest
WORKDIR /opt/app-root/src
COPY package*.json ./
RUN npm ci --omit=dev
COPY . .
EXPOSE 8080
USER 1001
CMD ["npm", "start"]
```
