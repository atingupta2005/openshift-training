# OpenShift Day 6 - Deployments, Rollouts, Probes & Resources

Four independent labs covering health probes, rolling updates, pause/resume, scaling, rollback, resource requests/limits, QoS classes, and scheduling troubleshooting.

## Setup

If you haven't cloned the repository or logged in yet, run:

```bash
git clone https://github.com/atingupta2005/openshift-training.git
cd openshift-training/day-06
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
```

Verify your project, permissions, and that no lab Deployments exist yet:

```bash
oc whoami
oc project
oc auth can-i create deployments.apps
oc auth can-i patch deployments.apps
oc auth can-i update deployments.apps --subresource=scale
oc auth can-i delete deployments.apps
oc auth can-i delete pods
oc get resourcequota,limitrange
oc get deployment d6-probes d6-rollout d6-resources d6-scheduling
```

**Expected output (when the project is clean)**
```text
Error from server (NotFound): deployments.apps "d6-probes" not found
Error from server (NotFound): deployments.apps "d6-rollout" not found
Error from server (NotFound): deployments.apps "d6-resources" not found
Error from server (NotFound): deployments.apps "d6-scheduling" not found
```

> **Tip:** Whenever a command uses `POD_NAME`, run `oc get pods` and copy the exact Pod name from the `NAME` column. Always clean up each lab before starting the next.

## Key Concepts

- **Deployment -> ReplicaSet -> Pod**: A **Deployment** is your app's blueprint (image, replicas, probes); its **ReplicaSet** makes sure the exact number of **Pods** stay running; if a Pod is deleted, the ReplicaSet automatically replaces it.
- **Rolling Updates & Rollbacks**: When you update a Deployment, OpenShift starts the new Pod and waits until it is Ready before stopping the old Pod (zero downtime). If an update breaks, `oc rollout undo` reverts to the last working version.
- **Probes**: **Readiness** is the "Open/Closed" sign controlling whether a Pod receives Service traffic; **Liveness** checks if the app is frozen and restarts the container if it fails repeatedly.
- **Requests, Limits & QoS**: `requests` is the minimum CPU/memory guaranteed to a Pod; `limits` is the maximum ceiling it cannot cross. Setting `requests < limits` gives **Burstable** QoS; setting `requests == limits` gives **Guaranteed** QoS (protected first under memory pressure).

## Lab 9.1 | Health probes and self-healing
Objective: observe the difference between a running Pod and a ready Pod, then verify replacement after deletion. Allow 35 minutes.

### 1. Deploy and inspect the healthy application

Deploy [probes.yaml](./probes.yaml). `--save-config` saves a snapshot of your original YAML inside the object (`last-applied-configuration` annotation). Later, when you run `oc apply`, OpenShift compares the **old snapshot vs new YAML vs live object** so it only updates or removes the exact fields you changed (without wiping out fields OpenShift manages itself) and avoids warnings.

```yaml
# From probes.yaml
readinessProbe:
  tcpSocket:
    port: 8080
  periodSeconds: 5
  failureThreshold: 2
livenessProbe:
  tcpSocket:
    port: 8080
  periodSeconds: 5
  initialDelaySeconds: 15
  failureThreshold: 3
```

```bash
oc create --save-config -f probes.yaml
oc rollout status deployment/d6-probes --timeout=120s
oc get pods -l training-day6=d6-probes
oc describe deployment d6-probes
```

**Expected output** *(pod name and age will vary)*
```text
deployment.apps/d6-probes created
Waiting for deployment "d6-probes" rollout to finish: 0 of 1 updated replicas are available...
deployment "d6-probes" successfully rolled out

NAME                         READY   STATUS    RESTARTS   AGE
d6-probes-786c74b748-z7tfw   1/1     Running   0          16s
```
In `oc describe deployment d6-probes`, verify:
```text
    Liveness:      tcp-socket :8080 delay=15s timeout=1s period=5s #success=1 #failure=3
    Readiness:     tcp-socket :8080 delay=0s timeout=1s period=5s #success=1 #failure=2
...
Conditions:
  Type           Status  Reason
  ----           ------  ------
  Available      True    MinimumReplicasAvailable
  Progressing    True    NewReplicaSetAvailable
```
- **Probe fields**: Think of **Readiness** like the "Open / Closed" sign on a shop door (tells OpenShift whether to send user traffic to this Pod), and **Liveness** like checking if the app is frozen (if it fails repeatedly, OpenShift restarts the container). `tcp-socket :8080` checks port 8080; `delay` is how long to wait after startup before checking; `period` is how often to check; `timeout` is how long to wait for a reply; `#success` / `#failure` are how many passes or failures in a row flip the status.
- **Conditions**: `Available: True` means at least one healthy Pod is ready for users; `Progressing: True` means the update finished rolling out.

### 2. Introduce a readiness failure

Apply [probes-bad.yaml](./probes-bad.yaml), which changes only `readinessProbe.tcpSocket.port` from `8080` to closed port `1`:

```bash
oc apply -f probes-bad.yaml
oc rollout status deployment/d6-probes --timeout=30s
oc get pods -l training-day6=d6-probes
oc get events --sort-by=.lastTimestamp
```

**Expected output**
```text
deployment.apps/d6-probes configured
Waiting for deployment "d6-probes" rollout to finish: 1 old replicas are pending termination...
error: timed out waiting for the condition

NAME                         READY   STATUS    RESTARTS   AGE
d6-probes-786c74b748-z7tfw   1/1     Running   0          69s
d6-probes-855957544f-r2bq5   0/1     Running   0          40s
```
If the apply command fails, do not assume the fault was introduced; inspect the error. Otherwise the timeout is expected because the new Pod cannot become ready: the new Pod shows `Running` with `0/1` ready, while the old healthy `1/1` Pod remains available. Inspect the new Pod:
```bash
oc describe pod POD_NAME
```

**Expected output (under `Readiness` and `Events`)**
```text
    Readiness:    tcp-socket :1 delay=0s timeout=1s period=5s #success=1 #failure=2
...
  Warning  Unhealthy  3s (x10 over 44s)  kubelet  spec.containers{web}: Readiness probe failed: dial tcp 10.131.4.227:1: connect: connection refused
```
Look for readiness probe failures on port `:1`. The liveness probe remains unchanged, so readiness failure alone does not restart the container (`RESTARTS` stays `0`). If quota prevents a second Pod, inspect the ReplicaSet events instead. Run `oc describe replicaset RS_NAME` using the matching ReplicaSet name from `oc get replicasets -l training-day6=d6-probes`.

### 3. Restore the original configuration
```bash
oc apply -f probes.yaml
oc rollout status deployment/d6-probes --timeout=120s
oc get pods -l training-day6=d6-probes
```

**Expected output**
```text
deployment.apps/d6-probes configured
deployment "d6-probes" successfully rolled out

NAME                         READY   STATUS    RESTARTS   AGE
d6-probes-786c74b748-z7tfw   1/1     Running   0          102s
```

## Lab 9.1 | Observe replacement
### 4. Delete only the healthy lab Pod
Use the exact name of the ready d6-probes Pod from the previous command. Do not delete any other Pod.
```bash
oc delete pod POD_NAME
oc get pods -l training-day6=d6-probes
oc rollout status deployment/d6-probes --timeout=120s
```

**Expected output**
```text
pod "d6-probes-786c74b748-z7tfw" deleted from <project> namespace
NAME                         READY   STATUS    RESTARTS   AGE
d6-probes-786c74b748-ttc25   1/1     Running   0          13s
deployment "d6-probes" successfully rolled out
```
Expected: the ReplicaSet automatically creates a brand-new replacement Pod (`-ttc25`) and brings it to `1/1 Running`. Just like a manager who makes sure there is always 1 person at the counter, OpenShift replaces any missing Pod to keep your desired count.

### 5. Cleanup
```bash
oc delete deployment d6-probes --ignore-not-found=true
```

**Expected output**
```text
deployment.apps "d6-probes" deleted from <project> namespace
```

## Discussion & Answers

- **Why can a Pod be `Running` but not `Ready` (`0/1`)?**
  Think of a coffee shop that just unlocked its doors (`Running`): the staff is inside, so the container is alive, **but** the espresso machine isn't warmed up yet (`Readiness` probe fails), so the "Open" sign stays off (`0/1`) and no customers (traffic) are sent to it.
- **What happens if `Liveness` fails repeatedly instead?**
  If Liveness fails 3 times (`#failure=3`), OpenShift assumes the app is stuck or frozen and **restarts the container** (`RESTARTS` count goes up).
- **What is a `Startup` probe for?**
  If an app takes a long time to boot (like a big oven warming up), a Startup probe pauses Liveness and Readiness checks until the app finishes starting - so OpenShift doesn't kill it too early.

### Readiness vs Liveness vs Startup Probes

| Aspect | Readiness Probe | Liveness Probe | Startup Probe |
|---|---|---|---|
| **Everyday analogy** | "Open / Closed" sign on the shop door | Checking if the worker inside is still awake | Giving a slow oven time to warm up before checking |
| **When it fails** | Container keeps running (not restarted) | `kubelet` kills and restarts the container | Delays Liveness & Readiness; restarts container if it exceeds failure limit |
| **Pod `READY` & `RESTARTS`** | `READY` becomes `0/1` (`Running`); `RESTARTS` stays `0` | `RESTARTS` increments (`1`, `2`, ...); `READY` drops to `0/1` during restart | `READY` stays `0/1` until it passes once |
| **What `Service` does** | Removes the Pod IP from `EndpointSlices` (no user traffic sent) | Traffic stops while container restarts (if Readiness also fails) | No traffic sent until Startup + Readiness pass |
| **What `Deployment` / `ReplicaSet` does** | Pauses rolling update if new Pod isn't Ready (keeps old healthy `1/1` Pod serving!) | Keeps the same Pod; does **not** create a new Pod name unless the Pod is deleted | Keeps the same Pod while waiting for slow boot |
| **When to use** | App needs warmup, is overloaded, or temporarily lost its DB/dependency | App is deadlocked, out of threads, or stuck and only a restart fixes it | Legacy/Java apps that take >30-60s to start up |

**Quick rule of thumb:**
- Use **Readiness** when the fix is *"stop sending traffic for a moment"* (like during startup, cache loading, or a rolling update).
- Use **Liveness** when the only fix is *"turn it off and back on again"* (deadlock or hung process).
- Never point Liveness at an external dependency (like a shared database) - if the DB blips, restarting all your app Pods makes it worse; use Readiness for that instead.

## Lab 9.2 | Rollout, scaling and rollback
Objective: manage rollout revisions and recover from an incorrect image update. Allow 40 minutes.

**Deployment vs Rollout (in plain English):**
- You **do not** create a separate Rollout object (`rollout.yaml` still has `kind: Deployment`, named `d6-rollout`). A **Deployment** is the object/blueprint, and a **Rollout** is the update process that runs automatically whenever you create or change that Deployment.
- **Why use `oc rollout` commands if a Deployment already updates itself?** Because `oc apply` returns in 0.1s without telling you if the new Pod actually started, and `oc apply` can't batch edits, undo a bad image in one command, or restart Pods when only a ConfigMap changed. `oc rollout` gives you `status` (wait/verify), `history` (see versions), `pause`/`resume` (batch edits), `undo` (1-second rollback), and `restart` (refresh Pods).

### 1. Start a fresh application

Deploy [rollout.yaml](./rollout.yaml) (`kind: Deployment`, `strategy.type: RollingUpdate`).

```bash
oc create --save-config -f rollout.yaml
oc rollout status deployment/d6-rollout --timeout=120s
oc rollout history deployment/d6-rollout
```

**Expected output**
```text
deployment.apps/d6-rollout created
Waiting for deployment "d6-rollout" rollout to finish: 0 of 1 updated replicas are available...
deployment "d6-rollout" successfully rolled out

deployment.apps/d6-rollout 
REVISION  CHANGE-CAUSE
1         <none>
```

### 2. Pause, change and resume

Normally, every change (`oc set env`, `oc set image`, `oc set resources`) immediately restarts your Pods. If you have 3 changes to make, that would cause 3 separate rollouts.

Think of `oc rollout pause` like adding items to a shopping cart without checking out yet:
- `oc rollout pause` holds new rollouts so the old Pod keeps serving undisturbed.
- `oc set env ...` updates the Deployment template, while `UP-TO-DATE` stays `0` (meaning 0 Pods have the new change yet).
- `oc rollout resume` "checks out" and applies all queued changes together in **one** rollout (creating `REVISION 2`).

```bash
oc rollout pause deployment/d6-rollout
oc set env deployment/d6-rollout DEMO_VERSION=v2
oc get deployment d6-rollout
oc rollout resume deployment/d6-rollout
oc rollout status deployment/d6-rollout --timeout=120s
oc rollout history deployment/d6-rollout
```

**Expected output**
```text
deployment.apps/d6-rollout paused
deployment.apps/d6-rollout updated
NAME         READY   UP-TO-DATE   AVAILABLE   AGE
d6-rollout   1/1     0            1           55s
deployment.apps/d6-rollout resumed
deployment "d6-rollout" successfully rolled out

deployment.apps/d6-rollout 
REVISION  CHANGE-CAUSE
1         <none>
2         <none>
```
In `oc get deployment d6-rollout` while paused: `READY 1/1` and `AVAILABLE 1` show the old Pod is still serving, while `UP-TO-DATE 0` shows the new `DEMO_VERSION=v2` change is waiting. After `oc rollout resume`, OpenShift creates Revision `2` (the env var updates the Pod template, though the sample web page stays the same).

### 3. Scale manually (if quota permits)

Scaling changes how many identical Pods run at once (useful for handling more traffic), then scales back down to `1`:

```bash
oc scale deployment/d6-rollout --replicas=2
oc rollout status deployment/d6-rollout --timeout=120s
oc get pods -l training-day6=d6-rollout
oc scale deployment/d6-rollout --replicas=1
oc rollout status deployment/d6-rollout --timeout=120s
```

**Expected output**
```text
deployment.apps/d6-rollout scaled
deployment "d6-rollout" successfully rolled out
NAME                         READY   STATUS    RESTARTS   AGE
d6-rollout-7765bcb5b-xpdlx   1/1     Running   0          29s
d6-rollout-7765bcb5b-xqsbv   1/1     Running   0          70s
deployment.apps/d6-rollout scaled
deployment "d6-rollout" successfully rolled out
```
If scaling is blocked by quota, return to one replica and continue only after the baseline is healthy. Autoscaling is discussed conceptually because metrics availability is not assumed.

## Lab 9.2 | Recover a broken update
### 4. Intentionally set an invalid image tag
```bash
oc set image deployment/d6-rollout web=registry.access.redhat.com/ubi9/httpd-24:d6-missing
oc rollout status deployment/d6-rollout --timeout=30s
oc get pods -l training-day6=d6-rollout
oc get events --sort-by=.lastTimestamp
```

**Expected output**
```text
deployment.apps/d6-rollout image updated
Waiting for deployment "d6-rollout" rollout to finish: 1 old replicas are pending termination...
error: timed out waiting for the condition

NAME                          READY   STATUS             RESTARTS   AGE
d6-rollout-7765bcb5b-xqsbv    1/1     Running            0          2m39s
d6-rollout-7cb658ff88-v5zkb   0/1     ImagePullBackOff   0          44s
```
In `oc get events`, look for:
```text
Warning  Failed  pod/d6-rollout-...  Failed to pull image "registry.access.redhat.com/ubi9/httpd-24:d6-missing": ... reading manifest d6-missing in registry.access.redhat.com/ubi9/httpd-24: manifest unknown
Warning  Failed  pod/d6-rollout-...  Error: ImagePullBackOff
```
The rollout fails as expected because the `:d6-missing` tag does not exist (`ImagePullBackOff`). Notice the old `1/1 Running` Pod stays up - `RollingUpdate` refuses to kill the healthy Pod until the new one is Ready, protecting users from downtime during a bad deploy.

### 5. Roll back if the bad update was accepted
```bash
oc rollout undo deployment/d6-rollout
oc rollout status deployment/d6-rollout --timeout=120s
oc rollout history deployment/d6-rollout
oc get pods -l training-day6=d6-rollout
```

**Expected output**
```text
deployment.apps/d6-rollout rolled back
deployment "d6-rollout" successfully rolled out
deployment.apps/d6-rollout 
REVISION  CHANGE-CAUSE
1         <none>
3         <none>
4         <none>

NAME                         READY   STATUS    RESTARTS   AGE
d6-rollout-7765bcb5b-xqsbv   1/1     Running   0          3m50s
```
*(You may see a warning about `last-applied-configuration` because `oc create --save-config` / `oc apply` was mixed with `oc set`/`oc rollout undo`; this is normal.)* Notice `oc rollout history` now shows `1, 3, 4` - `undo` copies the working Revision back to the front as a new revision number (`4`) rather than deleting history.

### 6. Cleanup
```bash
oc delete deployment d6-rollout --ignore-not-found=true
```

**Expected output**
```text
deployment.apps "d6-rollout" deleted from <project> namespace
```

## Lab 10.1 | Resource requests, limits and QoS
Objective: compare Burstable and Guaranteed resource configurations. Allow 30 minutes.

### 1. Create the application

Deploy [resources.yaml](./resources.yaml), which sets `requests` lower than `limits`:

```yaml
# From resources.yaml (requests < limits -> Burstable QoS)
resources:
  requests:
    cpu: 50m
    memory: 64Mi
  limits:
    cpu: 200m
    memory: 256Mi
```

```bash
oc create --save-config -f resources.yaml
oc rollout status deployment/d6-resources --timeout=120s
oc get pods -l training-day6=d6-resources
```

**Expected output**
```text
deployment.apps/d6-resources created
deployment "d6-resources" successfully rolled out
NAME                            READY   STATUS    RESTARTS   AGE
d6-resources-57466784dc-rskzk   1/1     Running   0          113s
```
The manifest requests 50m CPU and 64Mi memory, with limits of 200m CPU and 256Mi memory.

### 2. Inspect the actual Pod
```bash
oc describe pod POD_NAME
oc get pod POD_NAME -o yaml
```

**Expected output (under `Containers` and `QoS Class` in `oc describe pod`)**
```text
    Limits:
      cpu:     200m
      memory:  256Mi
    Requests:
      cpu:        50m
      memory:     64Mi
...
QoS Class:                   Burstable
```
`QoS Class: Burstable` happens because `requests` (`50m`/`64Mi`) are smaller than `limits` (`200m`/`256Mi`):
- **Analogy**: Like booking a small 2-seat table with permission to pull up extra chairs if the room is quiet.
- **When to use Burstable**: Web apps, REST APIs, or dev/test services that stay light most of the time and only need extra CPU/memory during short traffic spikes.
- **When NOT to use Burstable**: Critical databases, Redis/Kafka, or payment/auth services where getting evicted first during node memory pressure is unacceptable (use `Guaranteed` instead).

### 3. Make requests equal to limits

`oc set resources ... -c web` updates CPU/memory requests and limits for the `web` container directly on the Deployment.

```bash
oc set resources deployment/d6-resources -c web --requests=cpu=200m,memory=256Mi --limits=cpu=200m,memory=256Mi
oc rollout status deployment/d6-resources --timeout=120s
oc get pods -l training-day6=d6-resources
oc describe pod POD_NAME
```

**Expected output** *(use the new Pod name)*
```text
deployment.apps/d6-resources resource requirements updated
deployment "d6-resources" successfully rolled out
NAME                            READY   STATUS    RESTARTS   AGE
d6-resources-68968df88b-74c7h   1/1     Running   0          22s
```
In `oc describe pod POD_NAME`:
```text
    Limits:
      cpu:     200m
      memory:  256Mi
    Requests:
      cpu:        200m
      memory:     256Mi
...
QoS Class:                   Guaranteed
```
`QoS Class: Guaranteed` happens because `requests` equal `limits` (`200m`/`256Mi`) for both CPU and memory. Like reserving a private booth, OpenShift locks in that exact capacity and protects `Guaranteed` Pods first when a node runs low on memory.

| QoS Class | Setting | Best for | Eviction priority |
|---|---|---|---|
| `BestEffort` | No requests or limits set | Disposable scratch jobs | Evicted **first** |
| `Burstable` | `requests < limits` (e.g. `50m`/`64Mi` -> `200m`/`256Mi`) | Web APIs, spiky workloads, dev/test | Evicted **second** |
| `Guaranteed` | `requests == limits` (e.g. `200m`/`256Mi` == `200m`/`256Mi`) | Databases, critical production apps | Evicted **last** |

*(If your project quota is nearly full and blocks the larger `200m`/`256Mi` Pod, you can restore the smaller `50m`/`64Mi` setting with `oc apply -f resources.yaml`, or proceed directly to Cleanup below.)*

### 4. Cleanup
```bash
oc delete deployment d6-resources --ignore-not-found=true
```

**Expected output**
```text
deployment.apps "d6-resources" deleted from <project> namespace
```

## Lab 10.2 | Resource troubleshooting
Objective: diagnose insufficient capacity from an example event and correct an invalid resource configuration without creating a large pending workload. Allow 25 minutes.

### 1. Create a healthy baseline
```bash
oc create --save-config -f scheduling.yaml
```

Continue only after creation succeeds.
```bash
oc rollout status deployment/d6-scheduling --timeout=120s
```

**Expected output**
```text
deployment.apps/d6-scheduling created
deployment "d6-scheduling" successfully rolled out
```

### 2. Understand a scheduling failure (`FailedScheduling` - sample event)
In a real cluster, if a Pod asks for more CPU/memory than any node has free (for example, requesting `16` CPUs on small worker nodes), the Pod is created but gets stuck in `Pending`. Running `oc describe pod` shows an event like this:

```text
Warning FailedScheduling              0/3 nodes are available:
3 Insufficient cpu.
```

*(Note: We do not intentionally create an oversized Pod on Developer Sandbox so we don't hit project quota; this is a sample event to recognize in real clusters.)* To fix `FailedScheduling`, check whether the Pod's `requests` are larger than the app actually needs or whether the namespace quota/cluster capacity is full.

### 3. Test an invalid YAML error using `--dry-run=server`
Unlike `FailedScheduling` (where the YAML is valid, the Pod is created, and it stays `Pending`), here we test a **YAML rule error** that the OpenShift API rejects immediately before any Pod is created:
- **[scheduling.yaml](./scheduling.yaml) (valid):** `requests.cpu: 50m`, `limits.cpu: 200m` (`50m <= 200m`).
- **[scheduling-bad.yaml](./scheduling-bad.yaml) (invalid):** `requests.cpu: 300m`, `limits.cpu: 200m` (invalid because your guaranteed minimum `300m` cannot be higher than your maximum limit `200m`).

**What is `--dry-run=server`?** Think of it like a **"test drive" or "spellcheck"** on the live OpenShift server: OpenShift runs all its validation rules against your YAML and tells you if it would pass or fail, **without saving or changing anything** in your project.

```bash
oc apply --dry-run=server -f scheduling-bad.yaml
```

**Expected output (rejected by API validation)**
```text
The Deployment "d6-scheduling" is invalid: spec.template.spec.containers[0].resources.requests: Invalid value: "300m": must be less than or equal to cpu limit of 200m
```

Now test the fixed file (`scheduling.yaml`) with the same server dry-run:
```bash
oc apply --dry-run=server -f scheduling.yaml
```

**Expected output (validation succeeds)**
```text
deployment.apps/d6-scheduling configured (server dry run)
```
Notice the `(server dry run)` message - your running `d6-scheduling` Deployment was never modified.

### 4. Verify and clean up
```bash
oc get pods -l training-day6=d6-scheduling
oc delete deployment d6-scheduling --ignore-not-found=true
```

**Expected output**
```text
NAME                             READY   STATUS    RESTARTS   AGE
d6-scheduling-7c88884878-n4q46   1/1     Running   0          35s
deployment.apps "d6-scheduling" deleted from <project> namespace
```

## Resource Troubleshooting - Quick Reference

- **CPU Throttling**: If a container hits its CPU `limit`, OpenShift slows it down (like a speed governor) - the Pod stays running, just slower.
- **OOMKilled (Memory Limit)**: If a container uses more memory than its `limit`, the kernel kills it (`OOMKilled`) and it restarts.
- **Eviction**: If a whole node runs out of memory or disk, OpenShift evicts lower-priority (`BestEffort` / `Burstable`) Pods first to protect `Guaranteed` Pods.
