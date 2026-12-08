# OpenShift Day 7 - Networking, Configuration, Secrets & Storage

Four labs covering Services (`ClusterIP`), internal DNS, Edge Routes, ConfigMaps, Secrets, and PersistentVolumeClaims (`PVCs`).

## Setup

If you haven't cloned the repository or logged in yet, run:

```bash
git clone https://github.com/atingupta2005/openshift-training.git
cd openshift-training/day-07
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
```

Verify your project, quota, and permissions (`yes` expected for each `can-i` check):

```bash
oc whoami
oc project
oc get resourcequota
oc auth can-i create deployments.apps
oc auth can-i create services
oc auth can-i create routes.route.openshift.io
oc auth can-i create configmaps
oc auth can-i create secrets
oc auth can-i create persistentvolumeclaims
oc auth can-i create pods/exec
```

> **Note:** Pod names, IPs, hostnames, and ages will vary in your output. Run commands one at a time, and clean up each lab before starting the next.

## Key Concepts

- **Service vs Route**: Pods get temporary IPs that change on every restart. A **Service** (`ClusterIP`) gives your app a permanent internal address and DNS name (`d7-network:8080`), while a **Route** exposes it to the outside world over `https://`.
- **ConfigMap vs Secret**: Never bake environment-specific settings or passwords into container images. Store regular settings in a **ConfigMap** and sensitive values (tokens, passwords) in a **Secret**.
- **Env Vars vs Mounted Files**: Environment variables are injected once when a Pod starts (requiring `oc rollout restart` to pick up changes); mounted ConfigMap/Secret files refresh automatically in the background (~30-60s).
- **Persistent Storage (`PVC`)**: A Pod's local disk disappears when the Pod is deleted. A **PersistentVolumeClaim (`PVC`)** requests durable storage (`1Gi` from `gp3`) that survives Pod restarts and replacements.

## Lab 6.1 + 6.2 - Services and Routes

Expose a web application internally with a `ClusterIP` Service and externally with an HTTPS Edge Route (35 min).

### Step 1 - Check for existing resources

Check all three names before creating anything. `oc get TYPE NAME` asks the API for one named object; NotFound means the name is free in this project.

```bash
oc get deployment d7-network
oc get service d7-network
oc get route d7-network
```

**Expected output**

```text
Error from server (NotFound) ...
```

All three must be absent. Forbidden is not a pass.

### Step 2 - Deploy the app and internal Service

Deploy the sample web app (`d7-network` Deployment) and its internal `ClusterIP` Service from [network.yaml](./network.yaml). Notice how the Service's `selector` matches the Pod's `labels` (`app: d7-network`) and routes traffic to the container's named port `http` (`8080`):

```yaml
# From network.yaml (Deployment -> Service wiring)
# Pod template:
metadata:
  labels:
    app: d7-network
...
ports:
- name: http
  containerPort: 8080
---
# Service:
spec:
  selector:
    app: d7-network   # matches template.metadata.labels on the Pod
  ports:
  - name: http
    port: 8080
    targetPort: http  # matches container port name "http"
```

```bash
oc create -f network.yaml
```

**Expected output**

```text
deployment.apps/d7-network created
service/d7-network created
```

If any creation fails, stop; a multi-object create can partially succeed.

### Step 3 - Wait for the Pod to be ready

Wait until the application is ready. `rollout status` watches the Deployment; `--timeout=180s` limits the wait to three minutes.

```bash
oc rollout status deployment/d7-network --timeout=180s
```

**Expected output**

```text
deployment "d7-network" successfully rolled out
```

Do not continue if the rollout times out.

### Step 4 - Check the internal Service IP

Check the Service's stable internal `CLUSTER-IP` and port (`8080/TCP`). Other Pods in the project can reach the app through this address or the Service name `d7-network` even if the Pod restarts and gets a new Pod IP.

```bash
oc get service d7-network
```

**Expected output**

```text
NAME TYPE CLUSTER-IP PORT(S)
d7-network ClusterIP 172.30.x.x 8080/TCP
```

`ClusterIP` (`172.30.x.x`) is reachable only inside the cluster; external clients cannot connect to it directly.

### Step 5 - Test internal DNS from inside the Pod

Request the Service by DNS name from inside a Pod; -- separates oc options from the container command.

```bash
oc exec deployment/d7-network -- python3 -c 'import urllib.request as u; print(u.urlopen("http://d7-network:8080/",timeout=10).read().decode())'
```

**Expected output**

```text
<h1>OpenShift Day 7</h1>
```

`--` separates `oc` flags from the command to run inside the container. Because OpenShift's built-in DNS resolves Service names inside the same project, `http://d7-network:8080/` reaches the Pod without needing its IP.

### Step 6 - Expose the Service externally with an Edge Route

Create an HTTPS Route with TLS ending at the router. The backend uses HTTP on the named Service port.

```bash
oc create route edge d7-network --service=d7-network --port=http
```

**Expected output**

```text
route.route.openshift.io/d7-network created
```

`edge` means HTTPS stops at the OpenShift router (like checking ID at a building's front desk), and traffic from the router to the Pod uses plain HTTP on the named port `http` (8080). Uses the cluster's default TLS certificate.

| Route Type | Where HTTPS ends | Traffic to Pod | When to use |
|---|---|---|---|
| `edge` | At the OpenShift router | Plain HTTP | Standard apps (easiest; uses cluster cert) |
| `passthrough` | Inside the Pod | Encrypted HTTPS | App must handle its own TLS certificate end-to-end |
| `reencrypt` | Router decrypts, then re-encrypts | Encrypted HTTPS | Strict security where internal traffic must also stay encrypted |

### Step 7 - Open the external Route URL

Find the assigned external hostname.

```bash
oc get route d7-network
```

**Expected output**

```text
NAME         HOST/PORT                                                         PATH   SERVICES     PORT   TERMINATION   WILDCARD
d7-network   d7-network-<project>.apps.<cluster-domain>                               d7-network   http   edge          None
```

Open `https://` followed by the actual `HOST/PORT` in a browser (or test from your terminal with `curl https://<HOST>`). Expected page: `<h1>OpenShift Day 7</h1>`. Do not use the example host literally.

### Step 8 - Clean up

Remove only the objects successfully created in this exercise. `oc delete TYPE NAME` requests deletion of that exact named object in the active project.

```bash
oc delete route d7-network
oc delete service d7-network
oc delete deployment d7-network
```

**Expected output**

```text
route.route.openshift.io "d7-network" deleted
service "d7-network" deleted
deployment.apps "d7-network" deleted
```


## Lab 7.1 - ConfigMaps

Compare environment variables with mounted configuration files (30 min). Steps 1-4 deploy and read the initial `DEV` value; Steps 5-9 update the ConfigMap to `PROD` and compare how env vars and mounted files behave.

> **Best Practice:** Always store settings in a **ConfigMap** instead of hardcoding values directly inside your Deployment YAML. When your app needs to pick up updates without restarting Pods (or needs full config files like `application.properties`), mount the ConfigMap as a **file** rather than an **env variable**.

### Step 1 - Check for existing resources

Check that both names are free.

```bash
oc get deployment d7-config
oc get configmap d7-config
```

**Expected output**

```text
Error from server (NotFound) ...
```


### Step 2 - Create the ConfigMap and Deployment

Create the `d7-config` ConfigMap (`APP_ENV: DEV`) along with the `d7-config` Deployment from [config.yaml](./config.yaml). The Deployment consumes `APP_ENV` in two ways at once: as an environment variable (`configMapKeyRef`) and as a mounted file (`/etc/day7-config/APP_ENV`):

```yaml
# From config.yaml (ConfigMap -> Pod wiring)
data:
  APP_ENV: DEV               # Key = "APP_ENV", Value = "DEV"
---
# Delivery 1: pick one specific key as an environment variable
env:
- name: APP_ENV
  valueFrom:
    configMapKeyRef:
      name: d7-config
      key: APP_ENV
# Delivery 2: mount ALL keys as files inside /etc/day7-config/
# (No key name needed here - every key becomes a file, and its value is the file content!)
volumeMounts:
- name: settings             # Matches volume nickname below
  mountPath: /etc/day7-config
  readOnly: true
volumes:
- name: settings             # Local volume nickname in this Pod
  configMap:
    name: d7-config          # References ConfigMap "d7-config"
```

```bash
oc create -f config.yaml
```

**Expected output**

```text
configmap/d7-config created
deployment.apps/d7-config created
```


### Step 3 - Wait for the Pod to be ready

Wait for the Deployment rollout to finish.

```bash
oc rollout status deployment/d7-config --timeout=180s
```

**Expected output**

```text
deployment "d7-config" successfully rolled out
```


### Step 4 - Read the initial value (env var vs mounted file)

Verify both delivery methods on the running Pod: `printenv` reads the container's environment variable, and `cat` reads the mounted file.

```bash
oc exec deployment/d7-config -- printenv APP_ENV
oc exec deployment/d7-config -- cat /etc/day7-config/APP_ENV
```

**Expected output**

```text
DEV
DEV
```

Both show `DEV` initially.

### Step 5 - Update the ConfigMap to PROD

Update `APP_ENV` inside the `d7-config` ConfigMap from `DEV` to `PROD` using a JSON merge patch (`--type=merge` changes only that single key). Because the Pod template itself did not change, OpenShift keeps the existing Pod running without restarting it.

```bash
oc patch configmap d7-config --type=merge -p '{"data":{"APP_ENV":"PROD"}}'
```

**Expected output**

```text
configmap/d7-config patched
```


### Step 6 - Compare live behavior (env var vs mounted file)

Check both values in the running Pod to see how OpenShift handles live ConfigMap updates. Environment variables are loaded once at container startup, so `printenv APP_ENV` stays `DEV` on the running Pod. Mounted ConfigMap files, however, are refreshed in the background by OpenShift (~30-60 seconds on Developer Sandbox), so `/etc/day7-config/APP_ENV` updates to `PROD` without a restart.

```bash
oc exec deployment/d7-config -- printenv APP_ENV
oc exec deployment/d7-config -- cat /etc/day7-config/APP_ENV
```

**Expected output**

```text
DEV
PROD
```

If the second command still shows `DEV`, wait 30 seconds and re-run just `oc exec deployment/d7-config -- cat /etc/day7-config/APP_ENV` before moving to Step 7.

### Step 7 - Restart the Deployment to refresh env vars

Trigger a rolling restart of `d7-config` so OpenShift replaces the Pod with a fresh container that reads the updated `PROD` value into its startup environment.

```bash
oc rollout restart deployment/d7-config
oc rollout status deployment/d7-config --timeout=180s
```

**Expected output**

```text
deployment.apps/d7-config restarted
deployment "d7-config" successfully rolled out
```

Because ConfigMap updates don't automatically restart Pods, `oc rollout restart` is what triggers the new Pod.

### Step 8 - Confirm the new Pod has APP_ENV=PROD

Verify the updated environment variable inside the new Pod.

```bash
oc exec deployment/d7-config -- printenv APP_ENV
```

**Expected output**

```text
PROD
```


### Step 9 - Clean up

Remove the `d7-config` Deployment and ConfigMap.

```bash
oc delete deployment d7-config
oc delete configmap d7-config
```

**Expected output**

```text
deployment.apps "d7-config" deleted
configmap "d7-config" deleted
```

## Lab 7.2 - Secrets

Mount sensitive data from an Opaque Secret as a read-only file without printing the value (20 min).

### Step 1 - Check for existing resources

Check both names before creation.

```bash
oc get deployment d7-secret
oc get secret d7-secret
```

**Expected output**

```text
Error from server (NotFound) ...
```


### Step 2 - Create the Secret and Deployment

Create the Secret and the Deployment from [secret.yaml](./secret.yaml). Notice that both the `Secret` and the `Deployment` happen to share the name `d7-secret` (`kind: Secret` vs `kind: Deployment`). Here is the 3-step wiring inside `secret.yaml`:
1. **Create the Secret (`kind: Secret`, `name: d7-secret`)**: `stringData` lets you write plain text (`demo-token: training-only`), and OpenShift automatically base64-encodes it.
2. **Attach it as a Pod volume (`volumes`)**: `secretName: d7-secret` pulls that Secret into the Pod under the local volume nickname `credentials`.
3. **Mount it into the container (`volumeMounts`)**: `name: credentials` mounts that volume read-only at `/etc/day7-secret`, turning each Secret key into a file (`/etc/day7-secret/demo-token`).

```yaml
# From secret.yaml (Secret -> Pod Volume -> Container Mount)
apiVersion: v1
kind: Secret
metadata:
  name: d7-secret              # 1. Secret object name
type: Opaque
stringData:
  demo-token: training-only    # Key "demo-token" becomes a file
---
        volumeMounts:
        - name: credentials    # 3. Matches volume nickname below
          mountPath: /etc/day7-secret
          readOnly: true
      volumes:
      - name: credentials      # 2. Local volume nickname in this Pod
        secret:
          secretName: d7-secret  # References Secret object "d7-secret"
```

```bash
oc create -f secret.yaml
```

**Expected output**

```text
secret/d7-secret created
deployment.apps/d7-secret created
```

This uses a sample value for the lab-never commit real credentials to Git.

### Step 3 - Wait for the Pod to be ready

Wait for the Deployment rollout to finish.

```bash
oc rollout status deployment/d7-secret --timeout=180s
```

**Expected output**

```text
deployment "d7-secret" successfully rolled out
```


### Step 4 - Inspect Secret metadata (without revealing values)

Inspect metadata without showing secret contents. `oc get secret NAME` returns the type and number of keys, not their values.

```bash
oc get secret d7-secret
```

**Expected output**

```text
NAME      TYPE     DATA
d7-secret Opaque   1
```

`Opaque` is OpenShift's default key-value Secret type (used for API keys, tokens, or passwords). `DATA: 1` shows the number of keys, never the secret value itself.

### Step 5 - Verify the app can read the Secret file

Verify the app can read the mounted Secret without printing the password to your terminal (good security practice so secrets don't end up in shell logs). `assert` checks that `/etc/day7-secret/demo-token` equals `training-only`.

```bash
oc exec deployment/d7-secret -- python3 -c 'from pathlib import Path; assert Path("/etc/day7-secret/demo-token").read_text()=="training-only"; print("Secret file readable")'
```

**Expected output**

```text
Secret file readable
```


### Step 6 - Clean up

Remove the `d7-secret` Deployment and Secret.

```bash
oc delete deployment d7-secret
oc delete secret d7-secret
```

**Expected output**

```text
deployment.apps "d7-secret" deleted
secret "d7-secret" deleted
```


## Lab 8.1 + 8.2 - Persistent storage

Create a PersistentVolumeClaim (PVC), write a file to it, replace the Pod, and verify the data survives (40 min).

> **PVC vs PV (in plain English):** A **PVC** (`PersistentVolumeClaim`) is your app's "storage request slip" (asking for `1Gi`). OpenShift automatically provisions a matching **PV** (`PersistentVolume`) disk from the cluster's `gp3` StorageClass and attaches it to your Pod at `/data`.

### Step 1 - Check for existing resources

Confirm no `d7-storage` Deployment or PVC exists yet.

```bash
oc get deployment d7-storage
oc get pvc d7-storage
```

**Expected output**

```text
Error from server (NotFound) ...
```

Both must be absent. Check `oc get resourcequota` if needed to confirm you have storage quota available (Developer Sandbox allows up to 10 PVCs / 80Gi).

### Step 2 - Create the 1Gi PVC and Deployment

Create a `1Gi` PVC and a Deployment mounting it at `/data` from [storage.yaml](./storage.yaml). Notice `strategy: Recreate` ensures the old Pod stops before a new Pod mounts the `ReadWriteOnce` claim:

```yaml
# From storage.yaml
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 1Gi
---
strategy:
  type: Recreate
volumeMounts:
- name: data
  mountPath: /data
volumes:
- name: data
  persistentVolumeClaim:
    claimName: d7-storage
```

```bash
oc create -f storage.yaml
```

**Expected output**

```text
persistentvolumeclaim/d7-storage created
deployment.apps/d7-storage created
```


### Step 3 - Wait for the PVC to bind and the Pod to start

Check claim binding and wait for the consuming Pod.

```bash
oc get pvc d7-storage
oc rollout status deployment/d7-storage --timeout=180s
```

**Expected output**

```text
NAME         STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   AGE
d7-storage   Bound    pvc-b31479b1-e1f9-4808-a16d-3dc70c8c4adb   1Gi        RWO            gp3            5s
deployment "d7-storage" successfully rolled out
```

- `STATUS: Bound` confirms OpenShift provisioned and attached a matching PersistentVolume from the `gp3` StorageClass.

| Access Mode | Meaning | Typical use |
|---|---|---|
| `RWO` (`ReadWriteOnce`) | Mounted read-write by **one node** at a time | Databases, single-Pod apps (used in this lab) |
| `RWX` (`ReadWriteMany`) | Mounted read-write by **multiple Pods/nodes** at once | Shared uploads, multi-replica web apps |
| `ROX` (`ReadOnlyMany`) | Mounted read-only by multiple nodes | Shared static assets |
- The first PVC check may show `Pending` if the StorageClass uses `WaitForFirstConsumer` (it binds once the Pod is scheduled). After rollout, confirm `Bound`:

```bash
oc get pvc d7-storage
```

Expected: `d7-storage Bound ... 1Gi` (capacity may be greater).

### Step 4 - Write a file to persistent storage

Write a sample text file inside the mounted PVC directory (`/data/message.txt`). Because `/data` is backed by the `d7-storage` PVC rather than the container's temporary filesystem, this file lives on the persistent volume outside the Pod.

```bash
oc exec deployment/d7-storage -- sh -c 'echo "Day 7 persistent data" > /data/message.txt'
```

**Expected output**

```text
No output on success.
```


### Step 5 - Read the file and record the current Pod name

Read the file and note the current Pod name so we can prove in Step 7 that a brand-new Pod still reads the exact same data from the PVC.

```bash
oc exec deployment/d7-storage -- cat /data/message.txt
oc get pods -l app=d7-storage
```

**Expected output**

```text
Day 7 persistent data
d7-storage-<old-id> 1/1 Running
```


### Step 6 - Restart the Deployment (new Pod, same PVC)

Replace the Pod while keeping the same PVC. `storage.yaml` uses `strategy: Recreate` (stops the old Pod before starting the new one) because an `RWO` (`ReadWriteOnce`) volume can only be attached to one Pod at a time.

```bash
oc rollout restart deployment/d7-storage
oc rollout status deployment/d7-storage --timeout=180s
```

**Expected output**

```text
deployment.apps/d7-storage restarted
deployment "d7-storage" successfully rolled out
```


### Step 7 - Confirm the new Pod still sees the saved file

Check that the Pod name changed, then read `/data/message.txt` again.

```bash
oc get pods -l app=d7-storage
oc exec deployment/d7-storage -- cat /data/message.txt
```

**Expected output**

```text
d7-storage-<new-id> 1/1 Running
Day 7 persistent data
```

Even though the old Pod was deleted and replaced, the new Pod reads the exact same `Day 7 persistent data` because it mounted the same `d7-storage` PVC.

### Step 8 - Delete the Deployment and wait for the Pod to stop

Delete the `d7-storage` Deployment first so the Pod releases its mount on the PVC before we delete the storage claim itself.

```bash
oc delete deployment d7-storage
```

**Expected output**

```text
deployment.apps "d7-storage" deleted
```

Wait until the Pod finishes terminating and `oc get pods` shows `No resources found` (confirming nothing is still using the PVC):

```bash
oc get pods -l app=d7-storage
```


### Step 9 - Delete the PVC

Delete the disposable training claim after verification.

```bash
oc delete pvc d7-storage
```

**Expected output**

```text
persistentvolumeclaim "d7-storage" deleted
```

Underlying data may be deleted by the reclaim policy. Never use this on real application data.

## Discussion & Answers

- **Why do we need a `Service` if every Pod already has an IP?**
  Pod IPs are temporary and change whenever a Pod is replaced. A `Service` (`ClusterIP`) works like a permanent office phone extension: callers always dial `d7-network:8080`, and OpenShift routes the call to whichever Pod is currently healthy.
- **Why did `/etc/day7-config/APP_ENV` update to `PROD`, while `printenv APP_ENV` stayed `DEV`?**
  A **ConfigMap** is where settings are stored; **env vars** and **mounted files** are two ways to deliver them into a Pod. In Linux/containers, env vars are handed to a process once at startup (OpenShift cannot change them inside a running process), so you run `oc rollout restart` for a fresh Pod to read `PROD`. Even with a restart, using a ConfigMap has a huge benefit: you **never rebuild the container image or edit the Deployment YAML** - the exact same image runs across Dev/Prod just by changing the ConfigMap. (Mounted files go one step further and refresh automatically in ~30-60s without any restart.)
- **Why delete the `Deployment` before deleting the `PVC`?**
  Just like safely ejecting a USB drive before erasing it, OpenShift protects in-use storage and waits until no Pod is mounting the PVC before deleting it.

| Need | Use | Updates without Pod restart? |
|---|---|---|
| Non-sensitive settings (`APP_ENV`, URLs) | `ConfigMap` | Mounted file: **Yes** (~30-60s); Env var: **No** |
| Sensitive data (passwords, API tokens) | `Secret` | Mounted file: **Yes** (~30-60s); Env var: **No** |

## Troubleshooting

### Application not ready

```bash
oc get pods
oc describe pod POD_NAME
oc get events --sort-by=.metadata.creationTimestamp
oc logs deployment/DEPLOYMENT_NAME
```

Use the actual Pod and Deployment names from `oc get pods`. Look at `Events` in `oc describe pod` for image pull or scheduling errors, and check `oc logs` for startup errors.

### Route or Service not responding

```bash
oc describe route d7-network
oc describe service d7-network
oc get endpointslices -l kubernetes.io/service-name=d7-network
```

Check that the Route is admitted, the named port (`http`) matches, and `EndpointSlices` shows a Pod IP (empty endpoints usually mean a label selector mismatch or a Pod that isn't Ready yet).

### PVC not bound or mounted

```bash
oc describe pvc d7-storage
oc get storageclass
oc describe deployment d7-storage
```

`Pending` is normal before the first Pod starts; if it stays `Pending` after Pod creation, check `Events` in `oc describe pvc d7-storage` for quota or StorageClass issues. If `/data` is not writable, check `oc exec deployment/d7-storage -- id` and `ls -ld /data`.


## YAML Quick Reference

| Field | Meaning |
|---|---|
| `metadata.name` | Name of the resource in your project |
| `selector.matchLabels` | Labels the Deployment manages |
| `template.metadata.labels` | Labels attached to its Pods |
| `containers.image` | Container image to run |
| `ports.targetPort` | Backend port or named container port |
| `env.valueFrom.configMapKeyRef` | ConfigMap key used for an environment variable |
| `volumeMounts` | Where a volume appears inside the container |
| `volumes` | Source of the mounted data |
| `persistentVolumeClaim.claimName` | Existing claim the Pod uses |

The supplied security and resource settings keep these small workloads suitable for restricted environments; leave them unchanged for these exercises.
