# OpenShift Day 10 - Helm, Templates and EX288 Practice Scenarios A-C

Deploy reusable applications and practise build, troubleshooting, rollback, storage and scaling workflows in your assigned Developer Sandbox project.

## Setup

Use Bash. Replace both angle-bracket placeholders with your own login details from the Developer Sandbox console before running the login command. If you already cloned the repository, pull the latest changes and enter its `day-10` folder instead of cloning again.

```bash
git clone https://github.com/atingupta2005/openshift-training.git
cd openshift-training/day-10
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
```

**Expected output**

```text
Cloning into 'openshift-training'...
(cd prints nothing on success)
Logged into "https://api.example.com:6443" as "student".
```

Verify your project, quota, and `helm` CLI (Helm automatically uses your active `oc login` kubeconfig - no `helm repo add` or extra setup is needed because `./chart.tgz` is local):

```bash
oc whoami
oc project
oc get resourcequota
helm version
```

**Expected output**

```text
student
Using project "student-dev" on server "https://api.example.com:6443".
NAME             AGE
compute-resources  2d
version.BuildInfo{Version:"v3.x.x", ...}
```

> **If `helm: command not found` (Linux / WSL / macOS):**
> ```bash
> curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
> ```
> On Windows PowerShell: `winget install Helm.Helm` (then reopen your terminal).

Use only your pre-assigned project ending in `-dev`. Keep the same Bash terminal open so variables (`PROJECT`, `CTX`, `IMG`, `BUILD_DIR`, `STABLE`) stay set.

Verify project permissions:

```bash
for check in \
  "create deployments.apps" \
  "patch deployments.apps" \
  "create pods --subresource=exec" \
  "create secrets" \
  "create buildconfigs.build.openshift.io" \
  "create buildconfigs.build.openshift.io --subresource=instantiate" \
  "create buildconfigs.build.openshift.io --subresource=instantiatebinary" \
  "create imagestreams.image.openshift.io" \
  "create routes.route.openshift.io" \
  "create persistentvolumeclaims" \
  "get builds.build.openshift.io --subresource=log" \
  "create services" \
  "create configmaps" \
  "list endpointslices.discovery.k8s.io"; do
  echo "$check: $(oc auth can-i $check)"
done
```

**Expected output**

```text
create deployments.apps: yes
patch deployments.apps: yes
...
list endpointslices.discovery.k8s.io: yes
```

If any check returns `no`, verify that you are in your `-dev` project before continuing. Names, ages, IDs, and hostnames in the examples below will differ in your environment.

## Key Concepts

- **Helm (`chart.tgz`, `values.yaml`)**: Standard Kubernetes package manager. Combines templates and default values into a chart, and tracks each install/upgrade as a release revision so you can roll back (`helm rollback`).
- **OpenShift Templates (`template.yaml`)**: OpenShift's built-in YAML parameterization (`oc process -f template.yaml -p ENV=test`). Generates standard Kubernetes resources once, without release history.
- **Build vs Runtime (`BuildConfig` vs `Deployment`)**: `BuildConfig` produces the container image (like a CI pipeline), while `Deployment` runs that image. Diagnose build failures (`oc logs build/...`) separately from Pod startup failures (`oc describe pod` / `oc logs`).
- **Storage, Config & Traffic**: A `PersistentVolumeClaim` (`PVC`) keeps data across Pod restarts, `ConfigMap`/`Secret` inject runtime config, and a `Service` + `Route` expose ready replicas externally.

| Concept | Plain Kubernetes | OpenShift Day 10 |
|---|---|---|
| **Packaged releases** | `helm install` / `upgrade` / `rollback` | Same `helm` CLI |
| **Parameterize YAML** | Kustomize / `envsubst` | `Template` (`oc process`) |
| **Build & image storage** | External CI + Docker Hub / ECR | `BuildConfig` + `ImageStream` |
| **External HTTP(S)** | `Ingress` | `Route` (`edge` TLS) |

For a broader summary of services OpenShift adds on top of Kubernetes, see [openshift-vs-kubernetes.md](./openshift-vs-kubernetes.md).

## Practical 1 - Helm install, upgrade and rollback (35 minutes)

### Step 1 - Check resource names

```bash
oc get deployment d10-helm --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

```bash
helm version
```

**Expected output**

```text
version.BuildInfo{Version:"v3.x.x", ...}
```

Lock `helm` to your current `-dev` project and kubeconfig context:

```bash
PROJECT=$(oc project -q) && CTX=$(oc config current-context) && printf "%s\n%s\n" "$PROJECT" "$CTX"
```

**Expected output**

```text
student-dev
student-context
```

Check that no release named `d10-helm` already exists (on Helm 3, add `--all` if you also want to see failed or pending releases):

```bash
helm list --filter '^d10-helm$' --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
NAME  NAMESPACE  REVISION  UPDATED  STATUS  CHART  APP VERSION
(no matching release)
```

### Step 2 - Inspect the chart

Helm builds a Deployment by combining your settings with a YAML template:

```text
+--------------------+     +------------------------+
| values.yaml        |     | deployment.tpl         |
| (default settings) |  +  | (YAML template)        |
+--------------------+     +------------------------+
           \                          /
            \  helm install/upgrade  /
             v                      v
      +------------------------------------+
      | Kubernetes Deployment (running Pod)|
      +------------------------------------+
```

- [Chart.yaml](./Chart.yaml): Package name and version.
- [values.yaml](./values.yaml): Default settings (`image`, `environment`, `replicas`).
- [chart.tgz](./chart.tgz): Packaged chart used by `helm install` ([deployment.tpl](./deployment.tpl) is the readable copy of its template, using a `tcpSocket` port `8080` check so `ubi9/httpd-24` becomes Ready without an `index.html`).

Open [values.yaml](./values.yaml). Focus on these fields:

```yaml
# Default settings for a release.
image: registry.access.redhat.com/ubi9/httpd-24:latest
environment: dev # Initial application environment
replicas: 1 # Start with one Pod
# Override environment during upgrade.
# Keep the application on port 8080.
```

See [Chart.yaml](./Chart.yaml), [deployment.tpl](./deployment.tpl) and [chart.tgz](./chart.tgz). Use the packaged chart for this exercise; values.yaml can be supplied directly as an override.

```bash
helm lint ./chart.tgz -f values.yaml
```

**Expected output**

```text
1 chart(s) linted, 0 chart(s) failed
```

```bash
helm template d10-helm ./chart.tgz -f values.yaml
```

**Expected output**

```text
---
# Source: day10-web/templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: "d10-helm"
...
```

### Step 3 - Install the release

The namespace and context keep Helm in your assigned project. --wait and --timeout bound the readiness wait; rollout status checks the Deployment update. The packaged [chart.tgz](./chart.tgz) uses [values.yaml](./values.yaml) for these settings:

```yaml
# Base values used for this release.
image: registry.access.redhat.com/ubi9/httpd-24:latest
environment: dev # APP_ENV inside the container
replicas: 1 # One replica initially
# Helm renders these into the Deployment.
# The readiness probe checks port 8080.
```

```bash
helm install d10-helm ./chart.tgz -f values.yaml --wait --timeout 120s --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
NAME: d10-helm
STATUS: deployed
REVISION: 1
```

```bash
oc rollout status deploy/d10-helm --timeout=120s
```

**Expected output**

```text
deployment "d10-helm" successfully rolled out
```

```bash
oc exec deploy/d10-helm -- printenv APP_ENV
```

**Expected output**

```text
dev
```

### Step 4 - Upgrade the release

--set replaces the default environment value for this release. The Pod template changes, so Kubernetes starts a rollout. The same [chart.tgz](./chart.tgz) and [values.yaml](./values.yaml) are used, with the command-line value taking precedence:

```yaml
# Base values remain unchanged on disk.
image: registry.access.redhat.com/ubi9/httpd-24:latest
environment: dev # --set environment=test overrides this
replicas: 1
# The release records the new environment.
# Kubernetes replaces the application Pods.
```

```bash
helm upgrade d10-helm ./chart.tgz -f values.yaml --set environment=test --wait --timeout 120s --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
STATUS: deployed
REVISION: 2
```

```bash
oc rollout status deploy/d10-helm --timeout=120s
```

**Expected output**

```text
deployment "d10-helm" successfully rolled out
```

```bash
oc exec deploy/d10-helm -- printenv APP_ENV
```

**Expected output**

```text
test
```

```bash
helm history d10-helm --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
REVISION  STATUS
1         superseded
2         deployed
```

### Step 5 - Roll back to the original values

REVISION identifies a saved release version. Rolling back creates a new revision containing the earlier configuration.

```bash
helm rollback d10-helm 1 --wait --timeout 120s --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
Rollback was a success! Happy Helming!
```

```bash
oc rollout status deploy/d10-helm --timeout=120s
```

**Expected output**

```text
deployment "d10-helm" successfully rolled out
```

```bash
oc exec deploy/d10-helm -- printenv APP_ENV
```

**Expected output**

```text
dev
```

```bash
helm history d10-helm --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
REVISION  STATUS
1         superseded
2         superseded
3         deployed
```

### Cleanup

Clean up all resources created in this practical:

```bash
helm uninstall d10-helm --namespace "$PROJECT" --kube-context "$CTX" --wait --timeout 120s
```

**Expected output**

```text
release "d10-helm" uninstalled
```

```bash
oc get deploy d10-helm --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

Confirm the release no longer appears by repeating the `helm list` command from Step 1.

## Practical 2 - Parameterize an OpenShift Template (30 minutes; Labs 15.1 and 15.2)

### Step 1 - Check resource names

```bash
oc get deployment d10-template --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

### Step 2 - Process and deploy defaults

- `--local`: Fills in the template on your machine without creating a `Template` object in the cluster.
- `--save-config`: Records the initial YAML so `oc apply` can update it cleanly in Step 3.
- `${{REPLICAS}}`: Double braces output an unquoted number (`1`), while `${ENV}` outputs text (`"dev"`).

Open [template.yaml](./template.yaml):

```yaml
parameters:
- name: REPLICAS
  value: "1" # Default count
objects:
- kind: Deployment
  spec:
    replicas: ${{REPLICAS}} # Typed number, not a string
```

```bash
(OUT=$(mktemp) && trap 'rm -f -- "$OUT"' EXIT && oc process --local -f template.yaml -o yaml > "$OUT" && test -s "$OUT" && oc create --save-config -f "$OUT")
```

**Expected output**

```text
deployment.apps/d10-template created
```

```bash
oc rollout status deploy/d10-template --timeout=120s
```

**Expected output**

```text
deployment "d10-template" successfully rolled out
```

```bash
oc exec deploy/d10-template -- printenv APP_ENV
```

**Expected output**

```text
dev
```

### Step 3 - Override image, environment and replicas

-p passes a named parameter. The image is explicitly supplied here using the same known UBI image; the environment and replica count change. Review [template.yaml](./template.yaml):

```yaml
parameters:
- name: IMAGE # Container image reference
  value: registry.access.redhat.com/ubi9/httpd-24:latest
- name: ENV # Application environment
  value: dev
- name: REPLICAS # Replaced with a numeric value
  value: "1"
```

```bash
(OUT=$(mktemp) && trap 'rm -f -- "$OUT"' EXIT && oc process --local -f template.yaml -p ENV=test -p IMAGE=registry.access.redhat.com/ubi9/httpd-24:latest -p REPLICAS=2 -o yaml > "$OUT" && test -s "$OUT" && oc apply -f "$OUT")
```

**Expected output**

```text
deployment.apps/d10-template configured
```

```bash
oc rollout status deploy/d10-template --timeout=120s
```

**Expected output**

```text
deployment "d10-template" successfully rolled out
```

```bash
oc get deploy d10-template
```

**Expected output**

```text
NAME           READY   UP-TO-DATE   AVAILABLE
d10-template   2/2     2            2
```

```bash
oc get deploy d10-template -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

**Expected output**

```text
registry.access.redhat.com/ubi9/httpd-24:latest
```

```bash
oc exec deploy/d10-template -- printenv APP_ENV
```

**Expected output**

```text
test
```

READY shows ready replicas against the desired count. -o jsonpath extracts a particular field rather than printing the entire object.

### Cleanup

Clean up all resources created in this practical:

```bash
oc delete deploy d10-template --ignore-not-found=true --cascade=foreground --wait=true --timeout=180s
```

**Expected output**

```text
deployment.apps "d10-template" deleted
```

```bash
oc get deploy d10-template --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

## Practical 3 - Build, deploy and expose (45 minutes; EX288 Set A)

Use your existing assigned project for this scenario. The BuildConfig pulls a public Git sample and uses a UBI 9 Node.js builder.

### Step 1 - Check resource names

```bash
oc get bc/d10-a is/d10-a deploy/d10-a cm/d10-a svc/d10-a route/d10-a --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

```bash
oc get builds -l buildconfig=d10-a -o name
```

**Expected output**

```text
(no output)
```

### Step 2 - Create the build configuration

```text
+-----------------+     +---------------+     +-------------------+     +----------------------+
| Git Repo        | --> | BuildConfig   | --> | Internal Registry | --> | app-a.yaml           |
| (nodejs-ex.git) |     | (d10-a:v1)    |     | (@sha256 digest)  |     | (Deployment + Route) |
+-----------------+     +---------------+     +-------------------+     +----------------------+
```

[build-a.yaml](./build-a.yaml) defines where the source code lives (`Git`) and where to push the built image (`d10-a:v1` in the internal registry):

```yaml
source:
  type: Git
  git:
    uri: https://github.com/sclorg/nodejs-ex.git
strategy:
  type: Source # S2I builder
output:
  to:
    kind: ImageStreamTag
    name: d10-a:v1 # Store result here
```

```bash
oc create -f build-a.yaml
```

**Expected output**

```text
imagestream.image.openshift.io/d10-a created
buildconfig.build.openshift.io/d10-a created
```

```bash
oc start-build d10-a --follow --wait
```

**Expected output**

```text
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d10-a@sha256:...
Push successful
```

```bash
oc get builds -l buildconfig=d10-a
```

**Expected output**

```text
NAME      TYPE     STATUS
d10-a-1   Source   Complete
```

```bash
oc get istag d10-a:v1
```

**Expected output**

```text
NAME       IMAGE REFERENCE
d10-a:v1   image-registry.openshift-image-registry.svc:5000/student-dev/d10-a@sha256:...
```

--follow streams build logs; --wait waits for the build result. STATUS must show Complete. If the build fails or the tag is missing, use Troubleshooting before deploying.

### Step 3 - Deploy the image and expose the application

`IMG=$(...)` reads the exact `@sha256` image address from `d10-a:v1`, and `sed` substitutes it into [app-a.yaml](./app-a.yaml) (which creates the `ConfigMap`, `Deployment`, `Service`, and HTTPS `Route`):

```yaml
env:
- name: APP_ENV
  valueFrom:
    configMapKeyRef:
      name: d10-a
      key: APP_ENV # External configuration
# The Service forwards traffic to port 8080.
```

```bash
IMG=$(oc get istag d10-a:v1 -o jsonpath='{.image.dockerImageReference}') && test -n "$IMG" && (OUT=$(mktemp) && trap 'rm -f -- "$OUT"' EXIT && sed "s|REPLACE_IMAGE|$IMG|g" app-a.yaml > "$OUT" && test -s "$OUT" && oc create -f "$OUT")
```

**Expected output**

```text
configmap/d10-a created
deployment.apps/d10-a created
service/d10-a created
route.route.openshift.io/d10-a created
```

```bash
oc rollout status deploy/d10-a --timeout=180s
```

**Expected output**

```text
deployment "d10-a" successfully rolled out
```

```bash
test "$(oc get deploy d10-a -o jsonpath='{.spec.template.spec.containers[0].image}')" = "$IMG" && echo image-match
```

**Expected output**

```text
image-match
```

```bash
oc exec deploy/d10-a -- printenv APP_ENV
```

**Expected output**

```text
training
```

```bash
oc get route d10-a
```

**Expected output**

```text
NAME    HOST/PORT                    SERVICES   PORT   TERMINATION
d10-a   d10-a-student-dev.apps...     d10-a      http   edge/Redirect
```

Open https:// followed by the actual HOST/PORT value in your browser.

**Expected output**

The Node.js sample application opens successfully.

```bash
oc get deploy d10-a
```

**Expected output**

```text
NAME    READY   UP-TO-DATE   AVAILABLE
d10-a   1/1     1            1
```

### Cleanup

Clean up the app, builds, BuildConfig, and ImageStream:

```bash
oc delete route/d10-a svc/d10-a deploy/d10-a cm/d10-a --ignore-not-found=true
```

**Expected output**

```text
route.route.openshift.io "d10-a" deleted
service "d10-a" deleted
deployment.apps "d10-a" deleted
configmap "d10-a" deleted
```

```bash
oc delete builds -l buildconfig=d10-a --ignore-not-found=true
```

**Expected output**

```text
build.build.openshift.io "d10-a-1" deleted
```

```bash
oc delete bc/d10-a is/d10-a --ignore-not-found=true
```

**Expected output**

```text
buildconfig.build.openshift.io "d10-a" deleted
imagestream.image.openshift.io "d10-a" deleted
```

```bash
oc get bc/d10-a is/d10-a deploy/d10-a cm/d10-a svc/d10-a route/d10-a --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

```bash
oc get builds -l buildconfig=d10-a -o name
```

**Expected output**

```text
(no output)
```

## Practical 4 - Debug, fix and rollback (50 minutes; EX288 Set B)

```text
+--------------------+     +-------------------+     +------------------+     +-------------------+
| Dockerfile.broken  | --> | Dockerfile.fixed  | --> | Strategic Patch  | --> | Crash -> Rollback |
| (build fails: 42)  |     | (d10-b:v1 pushed) |     | (STABLE = rev 2) |     | (undo to STABLE)  |
+--------------------+     +-------------------+     +------------------+     +-------------------+
```

### Step 1 - Check resource names

```bash
oc get bc/d10-b is/d10-b deploy/d10-b --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

```bash
oc get builds -l buildconfig=d10-b -o name
```

**Expected output**

```text
(no output)
```

### Step 2 - Trigger a broken binary build

The build context is a temporary local folder, not part of the repository. Use [Dockerfile.broken](./Dockerfile.broken) and [index.html](./index.html). That Dockerfile exits with code `42` on purpose so we can read the build logs and fix it.

Open [build-b.yaml](./build-b.yaml). Focus on these fields:

```yaml
source:
  type: Binary # Upload local source
strategy:
  type: Docker
  dockerStrategy: {}
output:
  to:
    kind: ImageStreamTag
    name: d10-b:v1
```

```bash
oc create -f build-b.yaml
```

**Expected output**

```text
imagestream.image.openshift.io/d10-b created
buildconfig.build.openshift.io/d10-b created
```

```bash
BUILD_DIR=$(mktemp -d) && cp Dockerfile.broken "$BUILD_DIR/Dockerfile" && cp index.html "$BUILD_DIR/index.html" && printf "%s\n" "$BUILD_DIR"
```

**Expected output**

```text
/tmp/tmp.XYZ123
```

```bash
oc start-build d10-b --from-dir="$BUILD_DIR" --follow --wait
```

**Expected output**

```text
...
RUN exit 42
... exit status 42
error: build d10-b-1 failed
```

```bash
oc get builds -l buildconfig=d10-b
```

**Expected output**

```text
NAME      STATUS
d10-b-1   Failed
```

```bash
oc logs build/d10-b-1
```

**Expected output**

```text
...
RUN exit 42
... exit status 42
```

If a retry changed the build name, copy the actual name from the build list. A different error, such as image pull failure, needs diagnosis before the next step.

### Step 3 - Repair the Dockerfile and rebuild

Replace only the temporary Dockerfile with [Dockerfile.fixed](./Dockerfile.fixed). --from-dir uploads that directory again, rather than relying on an earlier build input.

```bash
cp Dockerfile.fixed "$BUILD_DIR/Dockerfile"
```

**Expected output**

```text
(no output)
```

```bash
oc start-build d10-b --from-dir="$BUILD_DIR" --follow --wait
```

**Expected output**

```text
...
Successfully pushed image-registry.openshift-image-registry.svc:5000/<project>/d10-b@sha256:...
Push successful
```

```bash
oc get builds -l buildconfig=d10-b
```

**Expected output**

```text
NAME      STATUS
d10-b-1   Failed
d10-b-2   Complete
```

```bash
oc get istag d10-b:v1
```

**Expected output**

```text
NAME       IMAGE REFERENCE
d10-b:v1   image-registry.openshift-image-registry.svc:5000/student-dev/d10-b@sha256:...
```

### Step 4 - Deploy and add health/resource settings

Deploy [app-b.yaml](./app-b.yaml) first, then use `--type=strategic` to update only the `web` container's CPU request (`20m`) and add a `livenessProbe` without replacing the whole Deployment. We save that working revision number in `STABLE` before breaking the app in Step 5:

```yaml
resources:
  requests:
    cpu: 10m # Baseline reservation
    memory: 32Mi
  limits:
    cpu: 200m
    memory: 128Mi
readinessProbe:
  httpGet:
    path: /
    port: 8080
```

```bash
IMG=$(oc get istag d10-b:v1 -o jsonpath='{.image.dockerImageReference}') && test -n "$IMG" && (OUT=$(mktemp) && trap 'rm -f -- "$OUT"' EXIT && sed "s|REPLACE_IMAGE|$IMG|g" app-b.yaml > "$OUT" && test -s "$OUT" && oc create -f "$OUT")
```

**Expected output**

```text
deployment.apps/d10-b created
```

```bash
oc rollout status deploy/d10-b --timeout=180s
```

**Expected output**

```text
deployment "d10-b" successfully rolled out
```

```bash
oc patch deploy d10-b --type=strategic -p '{"spec":{"template":{"spec":{"containers":[{"name":"web","resources":{"requests":{"cpu":"20m"}},"livenessProbe":{"httpGet":{"path":"/","port":8080},"initialDelaySeconds":10,"periodSeconds":10}}]}}}}'
```

**Expected output**

```text
deployment.apps/d10-b patched
```

```bash
oc rollout status deploy/d10-b --timeout=180s
```

**Expected output**

```text
deployment "d10-b" successfully rolled out
```

```bash
oc rollout history deploy/d10-b
```

**Expected output**

```text
REVISION  CHANGE-CAUSE
1         <none>
2         <none>
```

```bash
STABLE=$(oc get deploy d10-b -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}') && test -n "$STABLE" && printf "Stable revision: %s\n" "$STABLE"
```

**Expected output**

```text
Stable revision: 2
```

### Step 5 - Introduce and diagnose a crash

The new Pod command exits with code 42. STATUS describes its current state; RESTARTS counts container restarts. Copy the new failing Pod name from the list, not the old healthy Pod.

```bash
oc patch deploy d10-b --type=strategic -p '{"spec":{"template":{"spec":{"containers":[{"name":"web","command":["/bin/sh","-c","echo intentional-crash; exit 42"]}]}}}}'
```

**Expected output**

```text
deployment.apps/d10-b patched
```

```bash
oc get pods -l app=d10-b
```

**Expected output**

```text
NAME                    READY   STATUS             RESTARTS
d10-b-abc123-old          1/1     Running            0
d10-b-def456-new          0/1     CrashLoopBackOff   1
```

Replace POD_NAME with the actual failing Pod name. If it is still starting, repeat the Pod list after a short pause.

```bash
oc describe pod POD_NAME
```

**Expected output**

```text
...
Last State: Terminated
  Exit Code: 42
...
```

```bash
oc logs POD_NAME --previous
```

**Expected output**

```text
intentional-crash
```

Use --previous after a restart; if the container has not restarted, use the current log command in Troubleshooting instead.

### Step 6 - Restore the recorded stable revision

--to-revision selects the known working Pod template. A rollback can reuse the earlier ReplicaSet and can create a new revision number.

```bash
test -n "$STABLE" && oc rollout undo deploy/d10-b --to-revision="$STABLE"
```

**Expected output**

```text
deployment.apps/d10-b rolled back
```

```bash
oc rollout status deploy/d10-b --timeout=180s
```

**Expected output**

```text
deployment "d10-b" successfully rolled out
```

```bash
oc get deploy d10-b -o jsonpath='{.spec.template.spec.containers[0].command}{"\n"}{.spec.template.spec.containers[0].resources.requests.cpu}{"\n"}{.spec.template.spec.containers[0].livenessProbe.httpGet.path}{"\n"}'
```

**Expected output**

```text
(blank first line)
20m
/
```

```bash
oc get deploy d10-b
```

**Expected output**

```text
NAME    READY   UP-TO-DATE   AVAILABLE
d10-b   1/1     1            1
```

### Cleanup

Clean up the Deployment, builds, BuildConfig, ImageStream, and temporary build directory:

```bash
oc delete deploy/d10-b --ignore-not-found=true --cascade=foreground --wait=true --timeout=180s
```

**Expected output**

```text
deployment.apps "d10-b" deleted
```

```bash
oc delete builds -l buildconfig=d10-b --ignore-not-found=true
```

**Expected output**

```text
build.build.openshift.io "d10-b-1" deleted
build.build.openshift.io "d10-b-2" deleted
```

```bash
oc delete bc/d10-b is/d10-b --ignore-not-found=true
```

**Expected output**

```text
buildconfig.build.openshift.io "d10-b" deleted
imagestream.image.openshift.io "d10-b" deleted
```

```bash
test -n "$BUILD_DIR" && test -d "$BUILD_DIR" && rm -f -- "$BUILD_DIR/Dockerfile" "$BUILD_DIR/index.html" && rmdir -- "$BUILD_DIR"
```

**Expected output**

```text
(no output)
```

```bash
oc get bc/d10-b is/d10-b deploy/d10-b --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

```bash
oc get builds -l buildconfig=d10-b -o name
```

**Expected output**

```text
(no output)
```

## Practical 5 - Storage, Secrets and scaling (40 minutes; EX288 Set C)

### Step 1 - Check resource names

```bash
oc get cm/d10-c-page pvc/d10-c-data secret/d10-c-secret deploy/d10-c-writer deploy/d10-c-web svc/d10-c-web route/d10-c-web --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

### Step 2 - Create persistent writer and web tier

```text
+----------------+     +--------------------+
| d10-c-writer   | --> | PVC: d10-c-data    |  (1Gi RWO - data survives Pod restarts)
+----------------+     +--------------------+

+----------------+     +--------------------+
| d10-c-web (x2) | <-- | Secret + ConfigMap |  (stateless - scales safely)
+----------------+     +--------------------+
```

[storage.yaml](./storage.yaml) keeps the storage writer separate from the web tier so `d10-c-web` can scale to multiple replicas without sharing a `ReadWriteOnce` (`RWO`) volume:

```yaml
volumeMounts:
- name: data
  mountPath: /data # Persistent application data
volumes:
- name: data
  persistentVolumeClaim:
    claimName: d10-c-data # Keep the same claim
```

```bash
oc create -f storage.yaml
```

**Expected output**

```text
configmap/d10-c-page created
persistentvolumeclaim/d10-c-data created
secret/d10-c-secret created
deployment.apps/d10-c-writer created
deployment.apps/d10-c-web created
service/d10-c-web created
route.route.openshift.io/d10-c-web created
```

```bash
oc rollout status deploy/d10-c-writer --timeout=180s
```

**Expected output**

```text
deployment "d10-c-writer" successfully rolled out
```

```bash
oc rollout status deploy/d10-c-web --timeout=180s
```

**Expected output**

```text
deployment "d10-c-web" successfully rolled out
```

```bash
oc get pvc d10-c-data
```

**Expected output**

```text
NAME         STATUS   VOLUME       CAPACITY   ACCESS MODES
d10-c-data   Bound    pvc-...      1Gi        RWO
```

Bound means the claim has storage assigned. Some storage classes bind only after the first consumer is scheduled.

### Step 3 - Consume the Secret and write data

Test the practice Secret without printing its value, then write and read a marker in the mounted volume.

```bash
oc exec deploy/d10-c-web -- sh -c 'test "$APP_KEY" = training-only && echo secret-ok'
```

**Expected output**

```text
secret-ok
```

```bash
oc exec deploy/d10-c-writer -- sh -c 'echo persistent-data > /data/marker.txt'
```

**Expected output**

```text
(no output)
```

```bash
oc exec deploy/d10-c-writer -- cat /data/marker.txt
```

**Expected output**

```text
persistent-data
```

### Step 4 - Replace the writer Pod

The UID uniquely identifies a Pod. Compare the old and new UIDs; the file must remain unchanged.

```bash
oc get pods -l app=d10-c-writer -o custom-columns=NAME:.metadata.name,UID:.metadata.uid
```

**Expected output**

```text
NAME                    UID
d10-c-writer-abc123       11111111-...
```

```bash
oc rollout restart deploy/d10-c-writer
```

**Expected output**

```text
deployment.apps/d10-c-writer restarted
```

```bash
oc rollout status deploy/d10-c-writer --timeout=180s
```

**Expected output**

```text
deployment "d10-c-writer" successfully rolled out
```

```bash
oc get pods -l app=d10-c-writer -o custom-columns=NAME:.metadata.name,UID:.metadata.uid
```

**Expected output**

```text
NAME                    UID
d10-c-writer-def456       22222222-...
```

```bash
oc exec deploy/d10-c-writer -- cat /data/marker.txt
```

**Expected output**

```text
persistent-data
```

### Step 5 - Scale the stateless web tier

EndpointSlices show the Service backends. Count distinct ready targetRef.name values, not raw IP addresses, because one Pod can have multiple addresses.

```bash
oc scale deploy/d10-c-web --replicas=2
```

**Expected output**

```text
deployment.apps/d10-c-web scaled
```

```bash
oc rollout status deploy/d10-c-web --timeout=180s
```

**Expected output**

```text
deployment "d10-c-web" successfully rolled out
```

```bash
oc get pods -l app=d10-c-web
```

**Expected output**

```text
NAME                   READY   STATUS
d10-c-web-abc123        1/1     Running
d10-c-web-def456        1/1     Running
```

```bash
oc get endpointslices -l kubernetes.io/service-name=d10-c-web -o yaml
```

**Expected output**

```text
...
endpoints:
- conditions:
    ready: true
  targetRef:
    name: d10-c-web-abc123
- conditions:
    ready: true
  targetRef:
    name: d10-c-web-def456
...
```

```bash
oc get route d10-c-web
```

**Expected output**

```text
NAME        HOST/PORT                       SERVICES
d10-c-web   d10-c-web-student-dev.apps...    d10-c-web
```

Open https:// followed by the actual HOST/PORT value in a browser.

**Expected output**

```text
Day 10 web tier ready
```

### Cleanup

Delete the Deployments first so the Pods release the PVC before deleting the claim:

```bash
oc delete deploy/d10-c-writer deploy/d10-c-web --ignore-not-found=true --cascade=foreground --wait=true --timeout=180s
```

**Expected output**

```text
deployment.apps "d10-c-writer" deleted
deployment.apps "d10-c-web" deleted
```

```bash
oc get pods -l app=d10-c-writer -o name
```

**Expected output**

```text
(no output)
```

```bash
oc get pods -l app=d10-c-web -o name
```

**Expected output**

```text
(no output)
```

```bash
oc delete route/d10-c-web svc/d10-c-web cm/d10-c-page secret/d10-c-secret pvc/d10-c-data --ignore-not-found=true --wait=true --timeout=180s
```

**Expected output**

```text
route.route.openshift.io "d10-c-web" deleted
service "d10-c-web" deleted
configmap "d10-c-page" deleted
secret "d10-c-secret" deleted
persistentvolumeclaim "d10-c-data" deleted
```

```bash
oc get cm/d10-c-page pvc/d10-c-data secret/d10-c-secret deploy/d10-c-writer deploy/d10-c-web svc/d10-c-web route/d10-c-web --ignore-not-found=true -o name
```

**Expected output**

```text
(no output)
```

## Discussion & Answers

**How is Helm different from an OpenShift Template?**
An OpenShift Template works like parameter substitution (`oc process`) that outputs raw YAML once. Helm packages templates plus default `values.yaml` and tracks every install or upgrade as a versioned release, so you can roll back (`helm rollback`).

| Tool | Main purpose | History |
|---|---|---|
| Raw YAML | Define resources directly | Managed separately |
| Template | Substitute parameters (`oc process`) | No built-in release history |
| Helm | Render and manage a release | Versioned release revisions |

**Why can a build succeed but the application still crash?**
Compiling or packaging an image only proves the build steps succeeded (like building an `.rpm` or Docker image). At runtime, the Pod can still crash if an environment variable, Secret, ConfigMap, or port configuration is wrong.

**Why does the file survive replacing a Pod?**
A PVC works like an external USB/network drive attached to a server: when OpenShift replaces the Pod, the new Pod mounts the same volume and reads the existing file.

**What does `helm rollback d10-helm 1` create?**
It creates a **new** release revision (Revision 3) whose configuration matches Revision 1, preserving the full audit history.

**Why record `STABLE` before introducing the crash in Set B?**
Recording the known-good Deployment revision lets `oc rollout undo --to-revision="$STABLE"` jump directly back to the verified Pod template (keeping the `20m` CPU request and `livenessProbe`), whereas a plain `oc rollout undo` only steps back one revision.

**Why scale `d10-c-web` instead of `d10-c-writer` in Set C?**
`d10-c-web` is stateless and can run multiple replicas safely behind a Service, whereas `d10-c-writer` mounts a `ReadWriteOnce` (`RWO`) PVC meant for single-node read-write access.

## Troubleshooting

Run only the commands for the symptom you have. Copy actual Pod or build names from the relevant list before replacing POD_NAME or BUILD_NAME.

### Helm release not ready

Inspect release state and Deployment conditions.

```bash
helm status d10-helm --namespace "$PROJECT" --kube-context "$CTX"
```

**Expected output**

```text
STATUS: deployed, failed or pending-upgrade
```

```bash
oc describe deploy d10-helm
```

**Expected output**

```text
Conditions:
  Available ...
  Progressing ...
```

### Build failed or still running

Find the actual build name and inspect logs. Use the first command for Set B; for Set A use the second command instead. Cancel only a running build from this lab before cleanup.

```bash
oc get builds -l buildconfig=d10-b
```

**Expected output**

```text
NAME      STATUS
d10-b-1   Failed
```

```bash
oc get builds -l buildconfig=d10-a
```

**Expected output**

```text
NAME      STATUS
d10-a-1   Complete or Failed
```

```bash
oc logs build/BUILD_NAME
```

**Expected output**

```text
Build output and error details
```

```bash
oc cancel-build BUILD_NAME
```

**Expected output**

```text
build.build.openshift.io/BUILD_NAME cancelled
```

### Pod not ready or crashes

Read events and current logs; use the actual Pod name.

```bash
oc get pods -l app=d10-b
```

**Expected output**

```text
NAME   READY   STATUS
```

```bash
oc describe pod POD_NAME
```

**Expected output**

```text
Events: ...
```

```bash
oc logs POD_NAME
```

**Expected output**

```text
Application log output
```

### PVC pending or permission denied

Inspect the claim and writer Pod. Check the events for storage class or quota errors; do not try to modify cluster security policies.

```bash
oc describe pvc d10-c-data
```

**Expected output**

```text
Status: Pending or Bound
Events: ...
```

```bash
oc get pods -l app=d10-c-writer
```

**Expected output**

```text
NAME   READY   STATUS
```

```bash
oc describe pod POD_NAME
```

**Expected output**

```text
Events: ...
```

```bash
oc exec deploy/d10-c-writer -- id
```

**Expected output**

```text
uid=100... gid=0(root) groups=...
```

### Route not opening

Inspect Route admission and ready Service backends.

```bash
oc describe route d10-c-web
```

**Expected output**

```text
Conditions:
  Type: Admitted
```

```bash
oc get endpointslices -l kubernetes.io/service-name=d10-c-web -o yaml
```

**Expected output**

```text
endpoints: ...
```
