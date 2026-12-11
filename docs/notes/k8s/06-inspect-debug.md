---
id: kubernetes-inspect-debug
topic: Kubernetes
subconcept: Inspect & debug
order: 60
---
# Kubernetes — Inspect & debug

## Quick recall

- I check the current kubeconfig context before changing resources; the same name can exist in several clusters or namespaces.
- Namespaced commands use the context’s namespace, or default when none is set. I use -n <namespace> to be explicit.
- I start with get pods, then describe the failing Pod for conditions and events, then inspect logs.

## Know which cluster and namespace I am inspecting

- I check the current kubeconfig context before changing resources; the same name can exist in several clusters or namespaces.
- Namespaced commands use the context’s namespace, or default when none is set. I use -n <namespace> to be explicit.
- I start with get pods, then describe the failing Pod for conditions and events, then inspect logs.
- Pending can mean scheduling or setup is blocked; describe and events show the specific reason.
- ImagePullBackOff points to a failed image pull. CrashLoopBackOff points to repeated container restarts; logs --previous may show the last crash.
- For a multi-container Pod, I use -c <container> with logs or exec. exec needs a running container and an installed executable.
- I use get events -n <namespace> when I need the sequence of cluster decisions around that resource.

## Check the active cluster context

Show which kubeconfig context kubectl currently uses.

```bash
kubectl config current-context
```

## Find Pods and investigate their status

- List Pods with node placement and IP addresses.
- Inspect a Pod’s configuration, conditions, and recent events.

```bash
kubectl get pods -o wide
kubectl describe pod <pod-name>
```

## Find cluster endpoints

- Show control-plane and marked service endpoints; not a full health check.

```bash
kubectl cluster-info
```

## Inspect node status

- List node readiness, roles, and Kubernetes versions.

```bash
kubectl get nodes
```

## Open a shell inside a container

- Open an interactive shell, if /bin/sh exists in the container.

```bash
kubectl exec -it <pod-name> -- /bin/sh
```

## Read container output

- Read a container’s stdout and stderr logs.

```bash
kubectl logs <pod-name>
```

## Read recent cluster events

Show namespace events in creation order; describe gives the events for one Pod.

```bash
kubectl get events -n <namespace> --sort-by=.metadata.creationTimestamp
```

## Read the previous container instance

Read logs from the previous terminated container instance, when one exists.

```bash
kubectl logs <pod-name> --previous
```
