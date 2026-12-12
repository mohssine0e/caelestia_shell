---
id: kubernetes-deployments
topic: Kubernetes
subconcept: Deployments
order: 30
---
# Kubernetes — Deployments

## Run and update replicated Pods

```diagram
title: Deployment reconciliation and rollout
Deployment desired replicas -> ReplicaSet
ReplicaSet -> Pod replicas
Deployment template change -> New ReplicaSet
New ReplicaSet -> Ready replacement Pods
Ready replacement Pods -> Old Pods scaled down
```

The Deployment controller creates or updates ReplicaSets; each ReplicaSet creates Pods from its template. Readiness gates a rollout so old replicas are removed as replacements become usable. A StatefulSet is a better fit when Pods need stable identity or ordered storage lifecycle.

### ReplicaSets and rollout

- I use a Deployment for interchangeable replicas. A StatefulSet fits Pods that need stable identity or persistent storage.
- A Deployment owns ReplicaSets; each ReplicaSet maintains the desired number of Pods from a Pod template.
- The selector must match the Pod template labels. The template is the blueprint for each new Pod.
- Changing the Pod template, such as its image, starts a new ReplicaSet and rolling update. Changing only replicas does not create a new revision.
- Readiness tells a Service when new Pods can receive traffic during a rollout.
- If I roll back a bad live revision, I also update my saved manifest or Git source so a later apply does not bring the bad image back.

### Deployment manifest

This is how I keep two NGINX Pods running

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx-deployment
spec:
  replicas: 2
  selector:
    matchLabels:
      app: nginx  # Must match template.metadata.labels
  template:
    metadata:
      labels:
        app: nginx
    spec:
      containers:
        - name: nginx
          image: nginx:stable  # Example tag; pin a digest for reproducibility
          ports:
            - containerPort: 80
```

## Apply a manifest

- Create or update the resources declared in this file.

```bash
kubectl apply -f deployment.yaml
```

## Change a live Deployment image

- Change the live Pod template; the YAML file stays unchanged.

```bash
kubectl set image deployment/nginx-deployment nginx=<image:tag>
```

## Delete resources from a manifest

- Delete the listed resources from the cluster; keep the local file.

```bash
kubectl delete -f deployment.yaml
```

## Roll back the live Deployment

Restore the previous rollout revision on the live Deployment; update the saved manifest too.

```bash
kubectl rollout undo deployment/nginx-deployment
```

## Watch a rollout

- Wait for the Deployment rollout to complete.

```bash
kubectl rollout status deployment/nginx-deployment
```
