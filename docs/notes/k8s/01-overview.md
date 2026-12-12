---
id: kubernetes-overview
topic: Kubernetes
subconcept: Overview
order: 10
---
# Kubernetes — Overview

## How the cluster is organized

```diagram
title: Kubernetes control plane
kubectl -> API server
API server -> etcd
API server -> Scheduler
API server -> Controller manager
```

```diagram
title: Worker node
API server -> Kubelet
Kubelet -> Container runtime
Container runtime -> Pod containers
```

The control plane stores and reconciles the cluster's desired state. Worker nodes run the assigned Pods. Components coordinate through the API; the control plane does not directly start containers on a worker.

### Control plane components

- API server — The front door for kubectl and components. It validates requests and exposes the Kubernetes API.
- etcd — The persistent key-value store for API data and cluster state. It does not hold my container images or application files.
- Controller manager — Runs controllers that watch resources through the API and act when actual state differs from desired state.
- Scheduler — Chooses a suitable node for a Pod that has not yet been assigned, considering resource needs and placement constraints.

### Worker node components

- Kubelet — The agent on each node. It observes assigned Pods and asks the container runtime to make their containers run.
- Container runtime — Pulls images and starts containers for the kubelet. Kubernetes coordinates it; it does not run images by itself.
- Pod networking — The cluster network implementation gives Pods connectivity. A Pod has its own IP; containers within that Pod share it.
- Service networking — A typical Service supplies a stable name and virtual address for changing Pods; a headless Service behaves differently.
- Cluster add-ons — DNS commonly resolves Service names. The exact networking and DNS implementations depend on the cluster.

### From manifest to running Pod

- Apply flow — kubectl sends a manifest to the API server, which stores the desired object in etcd.
- Workload flow — A controller creates the required Pod objects; the scheduler assigns unscheduled Pods to nodes.
- Node flow — The kubelet on each assigned node starts the containers and reports status through the API.
- Failure flow — If a managed Pod disappears, its controller works toward the requested replica count by creating a replacement Pod.

## What Kubernetes manages

### Purpose and name

- Definition — Kubernetes (K8s) is an open-source system for deploying and managing containerized applications across a cluster.
- Why it exists — When containers must run across machines, it coordinates placement, replicas, recovery, updates, and access to them.
- Name — Kubernetes means “helmsman” or “pilot” in Greek; K8s replaces the eight letters between K and s.

### Objects and desired state

- Cluster — A control plane manages the cluster; worker nodes provide the machines on which application Pods run.
- Node — One physical or virtual machine registered with the cluster. A Pod is scheduled onto one node at a time.
- API object — A saved resource such as a Deployment, Pod, or Service. Metadata identifies it; spec expresses intent; status reports observed state.
- Desired state — I declare what should exist, usually in a manifest. Kubernetes continually compares that intent with what exists now.
- Reconciliation — Controllers make repeated adjustments until observed state approaches desired state. This is a continuing loop, not a one-time script.
