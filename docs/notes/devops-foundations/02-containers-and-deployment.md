---
id: devops-containers-deployment
topic: DevOps Foundations
subconcept: Containers & deployment
order: 20
---
# DevOps — Containers & deployment

A container image packages an application and its user-space dependencies into immutable layers. At runtime, a container is an isolated process with configured namespaces, resource limits, filesystem mounts, and networking; it shares the host kernel. This makes packaging repeatable, but it does not make a process secure or automatically highly available.

## Build once, run in an environment

```diagram
title: Container build and runtime
Source and build definition -> Image layers
Image layers -> Image registry
Image registry -> Deployment platform
Deployment platform -> Container runtime
Container runtime -> Isolated application process
```

The registry distributes images; the runtime starts them on a host or cluster. Configuration and secrets should be injected at runtime so the same artifact can move between environments. Persist state in an explicit data service or volume instead of assuming the container's writable layer survives replacement.

```dockerfile
FROM eclipse-temurin:21-jre
WORKDIR /app
COPY app.jar app.jar
USER 10001
ENTRYPOINT ["java", "-jar", "app.jar"]
```

## Operational limits and supply chain

Set CPU/memory requests and limits in the orchestrator, run as a non-root user where possible, and expose only needed ports. Pin production image references by digest when reproducibility matters. Scan dependencies and images, protect build credentials, and treat a compromised build pipeline as a production security incident.

Containers are not virtual machines: they do not ship a separate kernel. Kernel sharing is efficient, while isolation depends on namespaces, cgroups, capabilities, seccomp, and host configuration. Use a VM or stronger sandbox when the threat model requires a separate kernel boundary.
