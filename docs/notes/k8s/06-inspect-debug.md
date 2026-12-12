---
id: kubernetes-inspect-debug
topic: Kubernetes
subconcept: Inspect & debug
order: 60
---
# Kubernetes — Inspect & debug

## Cluster and namespace

I check the current context before changing resources: the same resource name can exist in several clusters. Namespaced commands use the context's namespace, or `default` if none is set. I add `-n <namespace>` when I need to be explicit.

```toolcard
{
  "commands": [
    {"cmd": "kubectl config current-context", "desc": "Show the active cluster context."},
    {"cmd": "kubectl get pods -n <namespace> -o wide", "desc": "List Pods, nodes, and IP addresses in one namespace."}
  ]
}
```

## Daily checks

I first list Pods, then describe the one that looks wrong. Conditions and events explain what Kubernetes tried to do; logs show what the container printed.

```toolcard
{
  "commands": [
    {"cmd": "kubectl get pods", "desc": "See Pod status in the current namespace."},
    {"cmd": "kubectl describe pod <pod-name>", "desc": "Inspect conditions, configuration, and recent events."},
    {"cmd": "kubectl logs <pod-name>", "desc": "Read stdout and stderr from the current container instance."}
  ]
}
```

## Troubleshooting

I use these when a Pod cannot start, a container restarted, or I need to inspect the container itself. `Pending` often points to scheduling or setup. `ImagePullBackOff` means an image pull failed. `CrashLoopBackOff` means the container keeps restarting; the previous logs may contain the crash.

```toolcard
{
  "commands": [
    {"cmd": "kubectl logs <pod-name> --previous", "desc": "Read logs from the last terminated instance."},
    {"cmd": "kubectl get events -n <namespace> --sort-by=.metadata.creationTimestamp", "desc": "See namespace events in time order."},
    {"cmd": "kubectl exec -it <pod-name> -- /bin/sh", "desc": "Open a shell if the container is running and has /bin/sh."}
  ]
}
```

For a Pod with several containers, I add `-c <container>` to `logs` or `exec`. If `exec` fails, I check whether the container is running and whether the requested shell exists.

## Cluster checks

I check node readiness or cluster endpoints when a problem reaches beyond one Pod.

```toolcard
{
  "commands": [
    {"cmd": "kubectl get nodes", "desc": "Check node readiness, roles, and versions."},
    {"cmd": "kubectl cluster-info", "desc": "Show control-plane and marked service endpoints; it is not a full health check."}
  ]
}
```
