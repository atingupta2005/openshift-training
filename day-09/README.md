# OpenShift Day 9 - Multi-Container Pods, RBAC, Security & Troubleshooting

Six practicals covering init/sidecar containers, ServiceAccounts and RoleBindings, non-root file permissions, and troubleshooting configuration, Service/Route selectors, and image pull errors.

## Setup

If you haven't cloned the repository or logged in yet, run:

```bash
git clone https://github.com/atingupta2005/openshift-training.git
cd openshift-training/day-09
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
```

Verify your project, quota, and permissions:

```bash
oc whoami
oc project
oc get resourcequota
oc auth can-i create pods
oc auth can-i get pods --subresource=log
oc auth can-i create pods --subresource=exec
oc auth can-i create serviceaccounts
oc auth can-i create roles.rbac.authorization.k8s.io
oc auth can-i create rolebindings.rbac.authorization.k8s.io
oc auth can-i list endpointslices.discovery.k8s.io
```

**Expected output**
```text
<your-username>
Using project "<your-username>-dev" on server "https://api.rm1.0a51.p1.openshiftapps.com:6443".
NAME                    REQUEST   LIMIT   AGE
compute-deploy          ...       ...     ...
...
yes (for each oc auth can-i check)
```

> **Note:** Pod names, UIDs, IPs, hostnames, and ages will vary in your output. Clean up each practical before starting the next.

## Key Concepts

Most of Day 9 uses standard Kubernetes concepts (`initContainers`, `Sidecars`, `RBAC`, `EndpointSlices`), with OpenShift adding strict default non-root security (`SCC`) and `Route` traffic routing:

- **Multi-Container Pods**: Containers in the same Pod share one network IP and `emptyDir` storage (which survives container restarts, but not Pod deletion). An **initContainer** runs first and exits before the app starts; a **sidecar** runs alongside the main app (for example, tailing shared logs).
- **RBAC (Role-Based Access Control)**: Same as Kubernetes RBAC - a **ServiceAccount** is the Pod's identity, a **Role** lists allowed actions (`get`/`list` Pods) inside a namespace, and a **RoleBinding** attaches that Role to the ServiceAccount.
- **Non-Root Security**: OpenShift's restricted Security Context Constraint (`SCC`) automatically runs containers with a random non-root UID (e.g. `1006000000`) and `gid=0`, preventing apps from running as `root` even if the image allows it.
- **Troubleshooting Flow**: Check Pod status (`oc get pods`), inspect events for scheduling or image errors (`oc describe pod`), and read app logs (`oc logs` or `--previous`).

| Topic | Plain Kubernetes | OpenShift Day 9 |
|---|---|---|
| **Init / Sidecar Pods** | `initContainers` + `emptyDir` | Same (`multi.yaml`) |
| **Pod API Permissions** | `ServiceAccount` + `Role` + `RoleBinding` | Same (`rbac.yaml`) |
| **Non-root UID enforcement** | Optional Pod Security Standards | Automatic project UID range via `SCC` (`security.yaml`) |
| **External HTTP(S) check** | `Service` + `EndpointSlices` + `Ingress` | `Service` + `EndpointSlices` + `Route` (`network.yaml`) |

---

## Practical 1 - Shared Volume, Init Container & Logging Sidecar (Labs 11.1 + 11.2)

### 1. Check for collisions and create the Pod

Create `d9-multi` from [multi.yaml](./multi.yaml), which defines one `initContainer` (`prepare`), two regular containers (`app`, `helper`), and a shared `emptyDir` volume mounted at `/work`:

```yaml
# From multi.yaml
initContainers:
- name: prepare        # writes "ready" to /work/app.log and exits
containers:
- name: app            # appends "application-heartbeat" every 5s
- name: helper         # sidecar running tail -f /work/app.log
volumes:
- name: shared
  emptyDir: {}
```

```bash
oc get pod/d9-multi --ignore-not-found=true
oc create -f multi.yaml
oc wait --for=condition=Ready pod/d9-multi --timeout=120s
oc get pod d9-multi
```

**Expected output**
```text
pod/d9-multi created
pod/d9-multi condition met
NAME       READY   STATUS    RESTARTS   AGE
d9-multi   2/2     Running   0          11s
```

- `oc wait --for=condition=Ready` blocks until all regular containers pass startup/readiness.
- `READY 2/2` counts the two regular containers (`app` and `helper`), not the init container `prepare` (which runs to completion before they start).
- `-c <container>` targets a specific container inside a multi-container Pod.

### 2. Inspect init container, shared file, and sidecar logs

```bash
oc logs d9-multi -c prepare
oc exec d9-multi -c app -- cat /work/app.log
oc logs d9-multi -c helper --tail=5
```

**Expected output**
- `oc logs d9-multi -c prepare`: no output (init writes directly to `/work/app.log`).
- `oc exec d9-multi -c app -- cat /work/app.log`:
```text
ready
application-heartbeat
```
- `oc logs d9-multi -c helper --tail=5`:
```text
application-heartbeat
application-heartbeat
...
```

### 3. Clean up

```bash
oc delete pod d9-multi
```

**Expected output**
```text
pod "d9-multi" deleted
```

---

## Practical 2 - ServiceAccount & Namespace RoleBinding (Labs 12.1 + 12.2)

> **How RBAC fits together (ID badge analogy):**
> - **`ServiceAccount` (`d9-reader`)**: The Pod's **ID badge** (who the app is).
> - **`Role` (`d9-reader`)**: The **permission list** (`get` and `list` Pods in this namespace only).
> - **`RoleBinding` (`d9-reader`)**: Attaches that permission list to that ID badge.

### 1. Check for collisions and create RBAC resources

Create the `ServiceAccount`, `Role`, `RoleBinding`, and `Deployment` from [rbac.yaml](./rbac.yaml):

```yaml
# From rbac.yaml
kind: Role
rules:
- apiGroups: ['']
  resources: [pods]
  verbs: [get, list]
---
kind: Deployment
spec:
  template:
    spec:
      serviceAccountName: d9-reader
      automountServiceAccountToken: true
```

```bash
oc get serviceaccount/d9-reader role/d9-reader rolebinding/d9-reader deployment/d9-identity --ignore-not-found=true
oc create -f rbac.yaml
oc rollout status deployment/d9-identity --timeout=120s
```

**Expected output**
```text
serviceaccount/d9-reader created
role.rbac.authorization.k8s.io/d9-reader created
rolebinding.rbac.authorization.k8s.io/d9-reader created
deployment.apps/d9-identity created
deployment "d9-identity" successfully rolled out
```

### 2. Verify ServiceAccount and RoleBinding

`-o jsonpath='{.spec.template.spec.serviceAccountName}'` extracts just the `serviceAccountName` field from the Deployment (`; echo` adds a newline).

```bash
oc get deployment d9-identity -o jsonpath='{.spec.template.spec.serviceAccountName}' ; echo
oc describe rolebinding d9-reader
```

**Expected output**
```text
d9-reader
Name:         d9-reader
...
Role:
  Kind:  Role
  Name:  d9-reader
Subjects:
  Kind            Name       Namespace
  ----            ----       ---------
  ServiceAccount  d9-reader
```

### 3. Test Kubernetes API access using the Pod's ServiceAccount token

Inside the Pod, OpenShift mounts the ServiceAccount's CA certificate (`ca.crt`), namespace (`namespace`), and bearer token (`token`) under `/var/run/secrets/kubernetes.io/serviceaccount`. `-w "%{http_code}\n"` prints only the HTTP status (`200` = allowed by the `d9-reader` Role; `403` = forbidden).

```bash
oc exec deployment/d9-identity -- sh -c '
D=/var/run/secrets/kubernetes.io/serviceaccount
curl -sS --connect-timeout 10 --max-time 20 --cacert "$D/ca.crt" \
  -H "Authorization: Bearer $(cat "$D/token")" \
  -o /dev/null -w "%{http_code}\n" \
  "https://kubernetes.default.svc/api/v1/namespaces/$(cat "$D/namespace")/pods"'
```

**Expected output**
```text
200
```

### 4. Clean up

```bash
oc delete -f rbac.yaml
```

**Expected output**
```text
serviceaccount "d9-reader" deleted
role.rbac.authorization.k8s.io "d9-reader" deleted
rolebinding.rbac.authorization.k8s.io "d9-reader" deleted
deployment.apps "d9-identity" deleted
```

---

## Practical 3 - Non-Root File Permissions (Labs 13.1 + 13.2)

### 1. Create the Pod and inspect the assigned non-root UID

Create `d9-security` from [security.yaml](./security.yaml), which starts with `/work/data` set to read-only (`chmod 400`) under a non-root container (`runAsNonRoot: true`):

```bash
oc get pod/d9-security --ignore-not-found=true
oc create -f security.yaml
oc wait --for=condition=Ready pod/d9-security --timeout=120s
oc exec d9-security -- id
```

**Expected output**
```text
pod/d9-security created
pod/d9-security condition met
uid=1006000000(1006000000) gid=0(root) groups=0(root),1006000000
```
OpenShift automatically assigns a random non-root UID from the project's allowed range (`1006000000`) via its `restricted-v2` SCC. Does `gid=0(root)` mean you are running as `root`? No - `uid=1006000000` is your non-root user, `gid=0` is only the group ID, and Linux file permissions still apply.

> **Three separate security checks:** **RBAC** decides if you can create a Pod, **SCC** decides if the Pod's security settings (such as non-root UID) are allowed, and **Linux file permissions** (`400` vs `600`) still control file access inside the running container.

### 2. Reproduce the permission error and fix it without root

The first command is expected to fail because `/work/data` is read-only:

```bash
oc exec d9-security -- sh -c 'echo test >> /work/data'
```

**Expected output**
```text
sh: line 1: /work/data: Permission denied
command terminated with exit code 1
```

Grant owner write permission (`chmod u+w`, changing mode `400` read-only to `600` read-write for the owner) and verify writing succeeds without needing `root`:

```bash
oc exec d9-security -- chmod u+w /work/data
oc exec d9-security -- sh -c 'echo fixed >> /work/data && cat /work/data'
```

**Expected output**
```text
initial
fixed
```

### 3. Clean up

```bash
oc delete pod d9-security
```

---

## Practical 4 - Diagnose & Fix Application Config Crash (Lab 14.1)

### 1. Deploy the misconfigured app and inspect logs

Deploy [config.yaml](./config.yaml), which sets `APP_MODE: broken` so the startup script prints `Invalid APP_MODE` and exits `1`:

```yaml
# From config.yaml
command: ['/bin/sh', '-c', 'if [ "$APP_MODE" != ready ]; then echo "Invalid APP_MODE"; exit 1; fi; echo "Configuration accepted"; sleep 3600']
env:
- name: APP_MODE
  value: broken
```

```bash
oc get deployment/d9-config --ignore-not-found=true
oc create -f config.yaml
sleep 10
oc get pods -l app=d9-config
oc logs deployment/d9-config
```

**Expected output**
```text
deployment.apps/d9-config created
NAME                        READY   STATUS             RESTARTS      AGE
d9-config-9fbd5c676-98wtk   0/1     CrashLoopBackOff   1 (11s ago)   15s
Invalid APP_MODE
```

`Invalid APP_MODE` in the logs explains why the container exited. `CrashLoopBackOff` means the app keeps crashing right after startup, so OpenShift waits longer between restart attempts (10s, 20s, 40s...).

### 2. Fix `APP_MODE` and verify the new Pod

```bash
oc set env deployment/d9-config APP_MODE=ready
oc rollout status deployment/d9-config --timeout=120s
oc get pods -l app=d9-config
```

Copy the new `1/1 Running` Pod name from `oc get pods` (or use `oc logs deployment/d9-config` once the old Pod terminates):

```bash
oc logs <NEW_POD_NAME>
```

**Expected output**
```text
Configuration accepted
```

### 3. Clean up

```bash
oc delete deployment d9-config
```

---

## Practical 5 - Diagnose Service Selector & Route Access (Lab 14.2)

### 1. Deploy app, Service (wrong selector), and Route

Deploy [network.yaml](./network.yaml), simulating a common typo where the Pod has label `app: d9-network` while the Service selects `app: wrong-selector`:

```yaml
# From network.yaml
# Pod template:
metadata:
  labels:
    app: d9-network
---
# Service:
spec:
  selector:
    app: wrong-selector   # does not match Pod label app: d9-network
```

```bash
oc get deployment/d9-network service/d9-network route/d9-network --ignore-not-found=true
oc create -f network.yaml
oc rollout status deployment/d9-network --timeout=120s
oc get route d9-network
```

Open `https://<HOST>` from the `HOST/PORT` column in your browser (or run `curl -i https://<HOST>/`). It returns `HTTP 503` because the Service has no endpoints.

### 2. Check EndpointSlices and Pod labels

```bash
oc get endpointslices -l kubernetes.io/service-name=d9-network -o wide
oc get pods -l app=d9-network --show-labels
```

**Expected output**
```text
NAME               ADDRESSTYPE   PORTS     ENDPOINTS   AGE
d9-network-xbw4m   IPv4          <unset>   <unset>     19s

NAME                          READY   STATUS    RESTARTS   AGE   LABELS
d9-network-5f74b5bc6b-kphsn   1/1     Running   0          23s   app=d9-network,...
```
`EndpointSlices` track the actual backend Pod IPs matching a Service's selector. `<unset>` means the selector matched no Pods (which causes the Route to return `503`).

### 3. Patch the Service selector and verify traffic

```bash
oc patch service d9-network --type=merge -p '{"spec":{"selector":{"app":"d9-network"}}}'
oc get endpointslices -l kubernetes.io/service-name=d9-network -o wide
```

**Expected output**
```text
service/d9-network patched
NAME               ADDRESSTYPE   PORTS   ENDPOINTS       AGE
d9-network-xbw4m   IPv4          8080    10.128.28.157   35s
```

Refresh `https://<HOST>/` in your browser (or `curl https://<HOST>/`) to see `<h1>OpenShift Day 9 - Network Fixed</h1>`.

### 4. Clean up

```bash
oc delete -f network.yaml
```

---

## Practical 6 - Diagnose & Fix Invalid Image Tag (Lab 14.3)

### 1. Deploy with an invalid image tag and inspect Events

Deploy [image.yaml](./image.yaml), which intentionally points to a nonexistent tag (`ubi-minimal:day9-invalid-tag`):

```yaml
# From image.yaml
containers:
- name: app
  image: registry.access.redhat.com/ubi9/ubi-minimal:day9-invalid-tag
```

```bash
oc get deployment/d9-image --ignore-not-found=true
oc create -f image.yaml
sleep 15
oc get pods -l app=d9-image
oc describe pod -l app=d9-image
```

**Expected output**
```text
NAME                        READY   STATUS             RESTARTS   AGE
d9-image-577f96d6b6-g6vsk   0/1     ImagePullBackOff   0          23s
```
In `Events` at the bottom of `oc describe pod`:
```text
Warning  Failed  ...  Failed to pull image "registry.access.redhat.com/ubi9/ubi-minimal:day9-invalid-tag": ... manifest unknown
Warning  Failed  ...  Error: ImagePullBackOff
```

`ImagePullBackOff` means OpenShift cannot download the container image (here `manifest unknown` means that tag does not exist in the registry), so it waits before retrying.

### 2. Update to a valid image tag and verify recovery

```bash
oc set image deployment/d9-image app=registry.access.redhat.com/ubi9/ubi-minimal:latest
oc rollout status deployment/d9-image --timeout=120s
oc get pods -l app=d9-image
```

**Expected output**
```text
deployment.apps/d9-image image updated
deployment "d9-image" successfully rolled out
NAME                        READY   STATUS    RESTARTS   AGE
d9-image-7db5fbc6cf-9lhb6   1/1     Running   0          8s
```

### 3. Clean up

```bash
oc delete deployment d9-image
```

---

## Discussion & Answers

- **How is an `initContainer` different from a sidecar container?**
  An `initContainer` (`prepare`) works like a bootstrap script that initializes files or waits for a dependency before the main server starts, then exits. A sidecar (`helper`) stays running alongside the main app (`app`) to assist it (for example, forwarding logs).
- **Why does OpenShift assign a random non-root UID (`1006000000`) with `gid=0`?**
  Running without `root` limits what an attacker can do if the app is compromised, while `gid=0` still lets the container access files owned by the root group inside the image.
- **What is the difference between a `Role` and a `ClusterRole`?**
  A `Role` grants permissions inside a single namespace (such as `d9-reader` reading Pods in your `-dev` project), whereas a `ClusterRole` defines permissions across the entire cluster.
- **Why did `d9-network` return `503` even when the Pod was `1/1 Running`?**
  The Service's `selector` label didn't match the Pod's label - like a load balancer pointing to a nonexistent backend label - so `EndpointSlices` stayed empty (`<unset>`) and the Route had nowhere to send traffic.

| Container Type | When it runs | Counted in `READY`? | Typical use |
|---|---|---|---|
| `initContainer` (`prepare`) | Runs first and must finish before app starts | **No** | Seed files, wait for DB, run migrations |
| Sidecar (`helper`) | Runs alongside the main app for the whole Pod life | **Yes** (`2/2`) | Ship logs, act as proxy, sync config |

### Troubleshooting Quick Reference

| Symptom | First command to check | Common cause & fix |
|---|---|---|
| `CrashLoopBackOff` / `Error` | `oc describe pod <POD_NAME>` (then `oc logs --previous`) | Bad env/config or app crash -> fix with `oc set env` or ConfigMap |
| `HTTP 503` on Route | `oc get endpointslices -l kubernetes.io/service-name=<svc>` | Empty `<unset>` endpoints -> fix Service `selector` to match Pod labels |
| `ImagePullBackOff` / `ErrImagePull` | `oc describe pod <POD_NAME>` (Events) | Wrong image tag or registry auth -> fix with `oc set image` |
| `API HTTP 403` | `oc describe rolebinding d9-reader` | Missing subject/Role/scope -> fix `Role` or `RoleBinding` |
| `Permission denied` on file write | `oc exec d9-security -- id` | Read-only mode (`400`) -> add owner write bit (`chmod u+w`) |

---

## Troubleshooting Reference

```bash
oc get pods
oc describe pod <POD_NAME>
oc logs <POD_NAME> --previous
oc rsh <POD_NAME>
oc get events --sort-by=.metadata.creationTimestamp
```
