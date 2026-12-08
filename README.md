# OpenShift Containerization for Developers - Labs

Hands-on labs and YAML manifests for Days 6-10 on Red Hat OpenShift Developer Sandbox.

## Modules

| Day | Topics | Lab Guide |
|---|---|---|
| [day-06](./day-06/README.md) | Rollouts, Health Probes, Resource Requests/Limits & Scheduling | [Day 6 Labs](./day-06/README.md) |
| [day-07](./day-07/README.md) | Services, Routes, ConfigMaps, Secrets & Persistent Storage | [Day 7 Labs](./day-07/README.md) |
| [day-08](./day-08/README.md) | Source-to-Image (S2I) & Container Builds | [Day 8 Labs](./day-08/README.md) |
| [day-09](./day-09/README.md) | Multi-Container Pods, RBAC, Security & Troubleshooting | [Day 9 Labs](./day-09/README.md) |
| [day-10](./day-10/README.md) | Helm, OpenShift Templates & EX288 Practice Scenarios | [Day 10 Labs](./day-10/README.md) |

## Quick Start (for Participants)

1. Clone this repository and open the day's folder:
   ```bash
   git clone https://github.com/atingupta2005/openshift-training.git
   cd openshift-training/day-07   # or day-06
   ```
2. Log in to your Red Hat Developer Sandbox (`Copy login command` from the OpenShift Web Console):
   ```bash
   oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER>
   oc project   # confirm you are in your assigned -dev project
   ```
3. Follow the `README.md` inside that day's folder.

## Prerequisites

- OpenShift CLI (`oc`) installed
- Active Red Hat Developer Sandbox account (`oc login --token=... --server=...`)
- Use your assigned `-dev` project (do not create new projects in Sandbox)
- Reference: [What OpenShift Adds on Top of Kubernetes](./day-10/openshift-vs-kubernetes.md)
