# What OpenShift Adds on Top of Kubernetes

OpenShift runs on top of Kubernetes. Standard Kubernetes resources work the same way, while OpenShift includes additional services for builds, routing, security, and cluster operations.

## Shared Kubernetes Resources

| Area | Kubernetes Resources |
|---|---|
| **Workloads** | `Pod`, `Deployment`, `ReplicaSet`, `StatefulSet`, `DaemonSet`, `Job`, `CronJob` |
| **Config & Storage** | `ConfigMap`, `Secret`, `PersistentVolumeClaim` (`PVC`), `emptyDir` |
| **Networking** | `Service` (`ClusterIP`), `EndpointSlices`, `NetworkPolicy`, `CoreDNS` |
| **Access & Quotas** | `ServiceAccount`, `Role`, `RoleBinding`, `ClusterRole`, `ResourceQuota`, `LimitRange` |
| **Scheduling & Health** | `requests` / `limits`, `QoS Class`, `readinessProbe`, `livenessProbe`, `startupProbe` |

## Additional OpenShift Services

| Area | OpenShift Service | Purpose | Plain Kubernetes Equivalent |
|---|---|---|---|
| **External Traffic** | **`Route`** (`route.openshift.io/v1`) | Built-in HAProxy router with `https://` URLs and `edge` / `passthrough` / `reencrypt` TLS | `Ingress` + external controller + cert-manager |
| **In-Cluster Builds** | **`BuildConfig` & `Build`** | Run container builds inside the cluster (`S2I` without a `Dockerfile`, `Docker` strategy, or `--from-dir` binary builds) | External CI (Jenkins, GitHub Actions) + `docker build` |
| **Image Registry** | **Internal Registry & `ImageStream`** | Cluster-local registry (`image-registry.openshift-image-registry.svc:5000`) and `ImageStreamTag` digest tracking | External registry (Docker Hub, ECR, Harbor) |
| **Parameterization** | **OpenShift `Template`** | `oc process` / `--param-file` substitutes `${PARAM}` placeholders into YAML (`Helm` is also supported) | `envsubst`, Kustomize, or Helm |
| **Pod Security** | **`SecurityContextConstraints` (`SCC`)** | Enforces non-root UID ranges (`restricted-v2`), drops capabilities, and blocks privileged containers by default | Pod Security Admission + OPA / Kyverno |
| **Multi-Tenancy** | **`Project` & OAuth (`oc login`)** | Built-in OAuth login and `Project` wrapper around Kubernetes `Namespace` with per-project isolation | External OIDC + raw `Namespace` |
| **Web Console & CLI** | **Developer Topology & `oc`** | Browser topology view, logs, and terminal, plus `oc` (`oc new-app`, `oc start-build`, `oc rsh`, `oc status`) | Kubernetes Dashboard + `kubectl` |
| **Monitoring** | **Prometheus Stack** | Pre-configured Prometheus, Alertmanager, and Console metrics dashboards | Manual kube-prometheus-stack install |
| **Add-On Catalog** | **OperatorHub (OLM)** | Catalog for installing and upgrading databases, Kafka, GitOps, and Pipelines | Manual Helm / Operator installs |
| **CI/CD & GitOps (Optional)** | **Pipelines & GitOps** | Tekton (`Task`, `Pipeline`, `PipelineRun`) and Argo CD integrations | Separate Tekton / Argo CD setup |
| **Serverless & Mesh (Optional)** | **Serverless & Service Mesh** | Knative (scale-to-zero) and Istio (mTLS, traffic routing) | Separate Knative / Istio setup |
