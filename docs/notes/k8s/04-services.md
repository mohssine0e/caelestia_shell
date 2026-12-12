---
id: kubernetes-services
topic: Kubernetes
subconcept: Services
order: 40
---
# Kubernetes — Services

## Reach changing Pods through a Service

```diagram
title: Stable Service routing to changing Pods
Client Pod -> Service DNS name
Service DNS name -> Service virtual IP
Service virtual IP -> EndpointSlice
EndpointSlice -> Ready Pod A
EndpointSlice -> Ready Pod B
```

The Service selector finds matching Pod labels, and EndpointSlices represent the current endpoints. When a Pod is replaced, the client keeps using the Service name while the endpoint set changes.

### Stable name and endpoints

- Pod IPs change as Pods are replaced. A Service gives clients a stable name and virtual IP for a matching group of Pods.
- The Service selector matches Pod labels; EndpointSlices track the current backing network endpoints.
- With cluster DNS enabled, a Pod can reach `nginx-service` in the same namespace, or `nginx-service.<namespace>` from another namespace.

### Ports and exposure

- port is the Service port; targetPort is the Pod’s receiving port. In our example, Service port 80 forwards to container port 80.
- Readiness affects which Pods receive normal Service traffic; an unready Pod is removed from the Service’s ready endpoints.
- I use ClusterIP for internal traffic, NodePort for direct node-port access, and LoadBalancer when an external load-balancer integration exists.

## Expose NGINX through NodePort

- With reachable node networking and the port allowed by firewalls, I can use `http://<node-ip>:30080`. Local clusters may need a tunnel or port mapping.

This is how I expose NGINX through a node port

```yaml
apiVersion: v1
kind: Service
metadata:
  name: nginx-service
spec:
  type: NodePort
  selector:
    app: nginx  # Matches the Deployment's Pod labels
  ports:
    - port: 80  # Service port inside the cluster
      targetPort: 80  # NGINX container's listening port
      nodePort: 30080  # Port exposed on eligible node addresses
```
