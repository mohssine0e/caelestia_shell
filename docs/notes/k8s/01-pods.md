---
id: kubernetes-pods
topic: Kubernetes
subconcept: Pods
order: 20
---
# Kubernetes — Pods

## Quick recall

- A Pod is Kubernetes' smallest schedulable unit: one or more containers sharing network and storage context.
- A controller normally owns Pods; change the controller to replace or scale them.

A **Pod** is the smallest deployable unit in Kubernetes. It wraps one or more tightly coupled containers that share **network (same IP)** and **storage volumes**.

```diagram
title: Pod Networking & Storage
Service -> Pod (10.244.1.8)
Pod (10.244.1.8) -> App Container (:8080)
Pod (10.244.1.8) -> Sidecar Container
App Container (:8080) -> Shared Volume
Sidecar Container -> Shared Volume
```

## Key Points

- Containers inside the same Pod talk over `localhost`.
- Pods are **ephemeral** — if a Pod dies, it is replaced with a new IP, never resurrected.
- In production, you rarely create bare Pods directly; a **Deployment** manages them for you.

> **Watch out:** Never rely on a Pod's IP address directly. Always route traffic through a **Service**.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web-pod
  labels:
    app: web
spec:
  containers:
    - name: nginx
      image: nginx:alpine
      ports:
        - containerPort: 80
```

```bash
# Inspect pods and watch status
kubectl get pods -o wide
kubectl describe pod web-pod
kubectl logs -f web-pod
```
