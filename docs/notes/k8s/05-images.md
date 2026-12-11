---
id: kubernetes-images
topic: Kubernetes
subconcept: Images
order: 50
---
# Kubernetes — Images

## Quick recall

- An image reference names a registry/repository plus a tag or digest. A tag is a movable name; a digest identifies exact content.
- imagePullPolicy controls when the kubelet asks the container runtime to pull an image.
- Always: contact the registry on each start to resolve the image; cached layers can still be reused.

## When Kubernetes pulls an image

- An image reference names a registry/repository plus a tag or digest. A tag is a movable name; a digest identifies exact content.
- imagePullPolicy controls when the kubelet asks the container runtime to pull an image.
- Always: contact the registry on each start to resolve the image; cached layers can still be reused.
- IfNotPresent: use a local image when present; otherwise pull it. Never: require a local image or startup fails.
- If omitted at object creation, :latest or no tag defaults to Always; other tags and digests default to IfNotPresent.
- Changing an image tag later does not change the pull policy already stored on the object.
- I pin a digest when reproducibility matters; a mutable tag can make replicas run different image contents over time.
- A private registry may need imagePullSecrets or node-level credentials. If a pull fails, I inspect Pod events and the image name.
