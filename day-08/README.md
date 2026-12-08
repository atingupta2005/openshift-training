# OpenShift Day 8 - Source-to-Image and Container Builds

Two labs covering Source-to-Image (S2I) builds from Git (`s2i.yaml`) and Dockerfile binary builds (`docker.yaml`) using the internal OpenShift image registry.

## Setup

If you haven't cloned the repository or logged in yet, run:

```bash
git clone https://github.com/atingupta2005/openshift-training.git
cd openshift-training/day-08
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
```

> **Note:** Keep using the same Bash terminal so shell variables (`IMAGE`, `OLD_IMAGE`) stay set. If you are on a remote VM, run `curl` in a second terminal on that same VM while `oc port-forward` is running.

Verify your project, quota, and permissions:

```bash
oc whoami
oc project
oc get resourcequota
oc auth can-i create buildconfigs.build.openshift.io
oc auth can-i create imagestreams.image.openshift.io
oc auth can-i create deployments.apps
oc auth can-i create pods --subresource=portforward
oc auth can-i get builds.build.openshift.io --subresource=log
oc auth can-i create buildconfigs.build.openshift.io --subresource=instantiate
oc auth can-i create buildconfigs.build.openshift.io --subresource=instantiatebinary
```

**Expected output**
```text
<your-username>
Using project "<your-username>-dev" on server "https://api.rm1.0a51.p1.openshiftapps.com:6443".
NAME                    REQUEST   LIMIT   AGE
compute-build           ...       ...     ...
...
yes (for each oc auth can-i check)
```

## Key Concepts

In plain Kubernetes, you build container images outside the cluster (for example with `docker build` in Jenkins or GitHub Actions) and push them to Docker Hub or ECR before a Deployment can pull them. OpenShift includes both a built-in build runner and a private registry inside the cluster:

- **Internal Image Registry**: OpenShift runs a private registry at `image-registry.openshift-image-registry.svc:5000`. Built images stay inside the cluster network instead of going out to Docker Hub.
- **ImageStream (`is`) and ImageStreamTag (`istag`)**: An `ImageStream` (`d8-s2i`) works like a repository in Docker Hub, and an `ImageStreamTag` (`d8-s2i:v1`, `d8-s2i:v2`) is a movable tag pointing to an immutable `@sha256` image digest.
- **BuildConfig (`bc`) vs Build**: A `BuildConfig` is the build definition (source, strategy, and output tag), similar to a CI pipeline config. Each `Build` (`d8-s2i-1`, `d8-s2i-2`) is one run inside a temporary Build Pod that stays in `Completed` state afterward so you can read its logs.
- **S2I vs Dockerfile Binary Build**: **S2I (`s2i.yaml`)** turns a Git repo into an image without a `Dockerfile` using a pre-built language image (`ubi9/nodejs-22` runs `npm install` via its built-in `assemble` script). **Binary Docker Build (`docker.yaml`)** lets you write your own `Dockerfile` and upload a local folder (`--from-dir=v1`) when you need full control over packages or files.

| Concept | Plain Kubernetes / CI | OpenShift Day 8 |
|---|---|---|
| **Build definition** | `Dockerfile` + Jenkins / GitHub Actions | `BuildConfig` (`bc`) |
| **Single build run** | One CI job / `docker build` | `Build` (`d8-s2i-1`) in a Build Pod |
| **No-Dockerfile build** | Standardized CI build script | Source-to-Image (`s2i.yaml`) |
| **Local folder build** | `docker build ./v1` | Binary build (`--from-dir=v1`) |
| **Registry & tags** | Docker Hub / ECR + `:v1` | Internal registry + `ImageStream` (`is` / `istag`) |

---

## Lab 4.1 + 4.2 - Source-to-Image (S2I) from Git

Build a Node.js application directly from Git using `ubi9/nodejs-22`, deploy `v1`, then patch the `BuildConfig` to output `v2` and roll out the update. (For a reference `s2i.yaml` with branch, monorepo, webhook, and `Dockerfile` comparison options, see [s2i-reference.md](./s2i-reference.md).)

### 1. Check for collisions

```bash
oc get bc,is,deploy d8-s2i --ignore-not-found=true
```

**Expected output**
```text
No output (names are free).
```

### 2. Create ImageStream and BuildConfig

Create the `d8-s2i` ImageStream and BuildConfig from [s2i.yaml](./s2i.yaml) (`triggers: []` disables auto-builds so builds only run when we run `oc start-build`):

```yaml
# From s2i.yaml
spec:
  source:
    type: Git
    git:
      uri: https://github.com/sclorg/nodejs-ex.git             # App source code
  strategy:
    type: Source
    sourceStrategy:
      from:
        kind: DockerImage
        name: registry.access.redhat.com/ubi9/nodejs-22:latest # S2I builder image
  output:
    to:
      kind: ImageStreamTag
      name: d8-s2i:v1
```

```bash
oc create -f s2i.yaml
```

**Expected output**
```text
imagestream.image.openshift.io/d8-s2i created
buildconfig.build.openshift.io/d8-s2i created
```

### 3. Build version 1

`oc start-build` starts a Build Pod (`d8-s2i-1-build`), clones `nodejs-ex.git`, runs `npm install`, and pushes the image to `d8-s2i:v1` in the internal registry. `--follow --wait` streams the logs and waits for completion (3-8 minutes on Sandbox; any `npm warn` lines are harmless):

```bash
oc start-build d8-s2i --follow --wait
```

**Expected output (first and last lines)**
```text
build.build.openshift.io/d8-s2i-1 started
...
Cloning "https://github.com/sclorg/nodejs-ex.git" ...
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d8-s2i@sha256:...
Push successful
```

### 4. Verify image and deploy

- `oc get builds`: `TYPE: Source` means S2I, `FROM: Git@<commit>` is the cloned commit, and `STATUS: Complete` confirms the push succeeded.
- `jsonpath='{.image.dockerImageReference}'`: grabs the full internal registry `@sha256:...` path (a short name like `d8-s2i:v1` would look on Docker Hub instead of OpenShift's internal registry).
- `--port=8080`: records the port on the Deployment and names the container `d8-s2i` (just like `kubectl create deployment`, it does not create a `Service` or `Route`).

```bash
oc get builds
oc get istag d8-s2i:v1
IMAGE=$(oc get istag d8-s2i:v1 -o jsonpath='{.image.dockerImageReference}')
printf '%s\n' "$IMAGE"
test -n "$IMAGE" && oc create deployment d8-s2i --image="$IMAGE" --port=8080
oc rollout status deployment/d8-s2i --timeout=180s
```

**Expected output**
```text
NAME       TYPE     FROM          STATUS     STARTED              DURATION
d8-s2i-1   Source   Git@5506d73   Complete   About a minute ago   1m53s
NAME        IMAGE REFERENCE                                                                      UPDATED
d8-s2i:v1   image-registry.openshift-image-registry.svc:5000/<project>/d8-s2i@sha256:...        11 seconds ago
image-registry.openshift-image-registry.svc:5000/<project>/d8-s2i@sha256:...
deployment.apps/d8-s2i created
deployment "d8-s2i" successfully rolled out
```

### 5. Verify the running application

`oc port-forward` opens a local tunnel to port `8080` in the Pod and stays in the foreground, so run `curl` in a second terminal on the same machine:

In Terminal 1:

```bash
oc port-forward deployment/d8-s2i 8080:8080
```

In Terminal 2 (on the same machine/VM):

```bash
curl -i http://localhost:8080
```

**Expected output**
```text
HTTP/1.1 200 OK
X-Powered-By: Express
...
    <title>Fruit Stock Management</title>
```

Stop `oc port-forward` in Terminal 1 with `Ctrl+C` before continuing.

### 6. Change build output to v2

Update only `spec.output.to.name` on the BuildConfig (`d8-s2i:v1` -> `d8-s2i:v2`). This leaves `:v1` untouched and waits for the next `oc start-build`.

```bash
oc patch bc d8-s2i --type=merge -p '{"spec":{"output":{"to":{"name":"d8-s2i:v2"}}}}'
```

**Expected output**
```text
buildconfig.build.openshift.io/d8-s2i patched
```

### 7. Run second build

```bash
oc start-build d8-s2i --follow --wait
```

**Expected output (first and last lines)**
```text
build.build.openshift.io/d8-s2i-2 started
...
Cloning "https://github.com/sclorg/nodejs-ex.git" ...
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d8-s2i@sha256:...
Push successful
```

### 8. Update Deployment and validate rollout

In `oc set image deployment/d8-s2i d8-s2i="$IMAGE"`, the second `d8-s2i` is the container name. Because the Git repo did not change, `v2` can sometimes match the `v1` digest; the `if` fallback runs `oc rollout restart` if they match (`CHANGE-CAUSE: <none>` in `oc rollout history` is normal).

```bash
oc get builds
oc get istag d8-s2i:v2
IMAGE=$(oc get istag d8-s2i:v2 -o jsonpath='{.image.dockerImageReference}')
printf '%s\n' "$IMAGE"
OLD_IMAGE=$(oc get deployment d8-s2i -o jsonpath='{.spec.template.spec.containers[0].image}')
test -n "$IMAGE" && oc set image deployment/d8-s2i d8-s2i="$IMAGE"
if [ -n "$IMAGE" ] && [ "$IMAGE" = "$OLD_IMAGE" ]; then oc rollout restart deployment/d8-s2i; fi
oc rollout status deployment/d8-s2i --timeout=180s
oc rollout history deployment/d8-s2i
```

**Expected output**
```text
...
deployment.apps/d8-s2i image updated
deployment "d8-s2i" successfully rolled out
deployment.apps/d8-s2i 
REVISION  CHANGE-CAUSE
1         <none>
2         <none>
```

### 9. Check HTTP again

In Terminal 1:

```bash
oc port-forward deployment/d8-s2i 8080:8080
```

In Terminal 2:

```bash
curl -i http://localhost:8080
```

**Expected output**
```text
HTTP/1.1 200 OK
...
    <title>Fruit Stock Management</title>
```

Stop `oc port-forward` with `Ctrl+C`.

### 10. Clean up

```bash
oc delete deployment/d8-s2i
oc delete buildconfig/d8-s2i
oc delete imagestream/d8-s2i
```

**Expected output**
```text
deployment.apps "d8-s2i" deleted
buildconfig.build.openshift.io "d8-s2i" deleted
imagestream.image.openshift.io "d8-s2i" deleted
```

---

## Lab 5.1 + 5.2 - Dockerfile Binary Build

Build a custom Apache HTTP image from local `v1/` and `v2/` directories (`Dockerfile` + `index.html`) using `--from-dir`, deploy `v1`, then roll out `v2`.

### 1. Check for collisions

```bash
oc get bc,is,deploy d8-docker --ignore-not-found=true
```

**Expected output**
```text
No output (names are free).
```

### 2. Create ImageStream and BuildConfig

Create the `d8-docker` ImageStream and BuildConfig from [docker.yaml](./docker.yaml) (which builds [v1/Dockerfile](./v1/Dockerfile) and later [v2/Dockerfile](./v2/Dockerfile)). Here `binary: {}` and `dockerStrategy: {}` tell OpenShift to accept an uploaded local folder (`--from-dir`) and look for `Dockerfile` at its root. `EXPOSE 8080` is used because OpenShift runs containers as non-root, where ports below `1024` are blocked.

```yaml
# From docker.yaml
spec:
  source:
    type: Binary
    binary: {}
  strategy:
    type: Docker
    dockerStrategy: {}
  output:
    to:
      kind: ImageStreamTag
      name: d8-docker:v1

# From v1/Dockerfile (v2/Dockerfile is identical, copying v2/index.html)
FROM registry.access.redhat.com/ubi9/httpd-24:latest
COPY index.html /var/www/html/index.html
EXPOSE 8080
```

```bash
oc create -f docker.yaml
```

**Expected output**
```text
imagestream.image.openshift.io/d8-docker created
buildconfig.build.openshift.io/d8-docker created
```

### 3. Build version 1 from local directory

`--from-dir=v1` packs the local `v1/` folder (`v1/Dockerfile` + `v1/index.html`) from your machine and uploads it to the Build Pod (`FROM: Binary@...`), instead of cloning from Git. (Step 7 later uses `--from-dir=v2` for `v2/`.)

```bash
oc start-build d8-docker --from-dir=v1 --follow --wait
```

**Expected output (first and last lines)**
```text
Uploading directory "v1" as binary input for the build ...
Uploading finished
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d8-docker@sha256:...
Push successful
```

### 4. Verify image and deploy

Here `oc get builds` shows `TYPE: Docker` and `FROM: Binary@...` for the uploaded folder build, then we deploy the `d8-docker:v1` digest just like in Lab 4:

```bash
oc get builds
oc get istag d8-docker:v1
IMAGE=$(oc get istag d8-docker:v1 -o jsonpath='{.image.dockerImageReference}')
printf '%s\n' "$IMAGE"
test -n "$IMAGE" && oc create deployment d8-docker --image="$IMAGE" --port=8080
oc rollout status deployment/d8-docker --timeout=180s
```

**Expected output**
```text
NAME          TYPE     FROM             STATUS     STARTED          DURATION
d8-docker-1   Docker   Binary@...       Complete   37 seconds ago   25s
NAME           IMAGE REFERENCE                                                                       UPDATED
d8-docker:v1   image-registry.openshift-image-registry.svc:5000/<project>/d8-docker@sha256:...       27 seconds ago
image-registry.openshift-image-registry.svc:5000/<project>/d8-docker@sha256:...
deployment.apps/d8-docker created
deployment "d8-docker" successfully rolled out
```

### 5. Verify version 1

In Terminal 1:

```bash
oc port-forward deployment/d8-docker 8080:8080
```

In Terminal 2:

```bash
curl -i http://localhost:8080
```

**Expected output**
```text
HTTP/1.1 200 OK
...
<h1>OpenShift Day 8 - v1</h1>
```

Stop `oc port-forward` with `Ctrl+C`.

### 6. Change build output to v2

Update `spec.output.to.name` from `d8-docker:v1` to `d8-docker:v2` so the next build writes to `:v2`.

```bash
oc patch bc d8-docker --type=merge -p '{"spec":{"output":{"to":{"name":"d8-docker:v2"}}}}'
```

**Expected output**
```text
buildconfig.build.openshift.io/d8-docker patched
```

### 7. Build version 2 from `v2/`

```bash
oc start-build d8-docker --from-dir=v2 --follow --wait
```

**Expected output (first and last lines)**
```text
Uploading directory "v2" as binary input for the build ...
Uploading finished
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d8-docker@sha256:...
Push successful
```

### 8. Update Deployment and validate rollout

Because `v2/index.html` changed (`v1` -> `v2`), the new build has a different `@sha256` digest (`$IMAGE != $OLD_IMAGE`), so `oc set image` triggers Revision 2 directly.

```bash
oc get builds
oc get istag d8-docker:v2
IMAGE=$(oc get istag d8-docker:v2 -o jsonpath='{.image.dockerImageReference}')
printf '%s\n' "$IMAGE"
OLD_IMAGE=$(oc get deployment d8-docker -o jsonpath='{.spec.template.spec.containers[0].image}')
test -n "$IMAGE" && test "$IMAGE" != "$OLD_IMAGE" && oc set image deployment/d8-docker d8-docker="$IMAGE"
oc rollout status deployment/d8-docker --timeout=180s
oc rollout history deployment/d8-docker
```

**Expected output**
```text
...
deployment.apps/d8-docker image updated
deployment "d8-docker" successfully rolled out
deployment.apps/d8-docker 
REVISION  CHANGE-CAUSE
1         <none>
2         <none>
```

### 9. Verify version 2

In Terminal 1:

```bash
oc port-forward deployment/d8-docker 8080:8080
```

In Terminal 2:

```bash
curl -i http://localhost:8080
```

**Expected output**
```text
HTTP/1.1 200 OK
...
<h1>OpenShift Day 8 - v2</h1>
```

Stop `oc port-forward` with `Ctrl+C`.

### 10. Clean up

```bash
oc delete deployment/d8-docker
oc delete buildconfig/d8-docker
oc delete imagestream/d8-docker
```

**Expected output**
```text
deployment.apps "d8-docker" deleted
buildconfig.build.openshift.io "d8-docker" deleted
imagestream.image.openshift.io "d8-docker" deleted
```

---

## Discussion & Answers

- **When should you pick S2I (`s2i.yaml`) vs a Dockerfile build (`docker.yaml`)?**
  Use S2I for standard language apps (Node.js, Python, Java) so developers don't have to maintain `Dockerfile`s and platform teams can patch the base builder image in one place. Use a Dockerfile build when you need custom Linux packages, config files, or custom build steps.
- **Why deploy the `@sha256:...` digest instead of `:v1`?**
  A tag like `:v1` can be overwritten by a later build, whereas `@sha256:...` pins the exact build digest so every Pod runs the same image.
- **Why does the Build Pod stay in `Completed` state after `oc start-build`?**
  OpenShift keeps finished Build Pods around so you can inspect their logs (`oc logs build/d8-s2i-1`). `successfulBuildsHistoryLimit: 2` cleans up older build records automatically.
- **Why did Lab 4 have an `if ... oc rollout restart` check while Lab 5 did not?**
  In Lab 4, the Git code did not change, so `v2` can sometimes produce the same `@sha256` digest as `v1` (where `oc set image` is a no-op). In Lab 5, `v2/index.html` changed, so `v2` always produces a new digest.

---

## Troubleshooting

Use these commands if a build or rollout fails (`oc logs build/<BUILD_NAME>` shows **build-time** errors such as `npm install` or `Dockerfile` failures, while `oc logs <POD_NAME>` shows **runtime** app logs):

```bash
oc get builds
oc describe build <BUILD_NAME>
oc logs build/<BUILD_NAME>
oc get pods
oc describe pod <POD_NAME>
oc logs <POD_NAME>
oc get events --sort-by=.metadata.creationTimestamp
```

- **Local port 8080 already in use**: Use `oc port-forward deployment/d8-s2i 8081:8080` and `curl -i http://localhost:8081`.
- **`AlreadyExists` when re-running a lab**: Clean up old objects first with `oc delete bc,is,deploy d8-s2i --ignore-not-found=true` (or `d8-docker`).
- **`Failed to stream the build logs` during `oc start-build --follow`**: If the cluster takes a few minutes to pull the `ubi9/nodejs-22` builder image on the first run, log streaming can time out while the build itself continues in the background. Check `oc get builds` and run `oc logs -f build/<BUILD_NAME>` once it is `Running`.
- **Inspect BuildConfig / ImageStream** (before cleanup): `oc get bc d8-s2i -o yaml` or `oc get is d8-s2i -o yaml`.
