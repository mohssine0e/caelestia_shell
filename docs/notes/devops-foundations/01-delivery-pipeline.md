---
id: devops-delivery-pipeline
topic: DevOps Foundations
subconcept: Delivery pipeline
order: 10
---
# DevOps — Delivery pipeline

DevOps is a way of organizing software delivery so development and operations share responsibility for reliable changes. It is not one job title or a collection of tools. Automation shortens feedback loops; small changes, observable systems, and clear ownership make failures easier to contain and learn from.

## From commit to production

```diagram
title: Continuous delivery path
Code commit -> Continuous integration
Continuous integration -> Build artifact
Build artifact -> Automated tests
Automated tests -> Deployment environment
Deployment environment -> Production release
Production release -> Monitoring and feedback
Monitoring and feedback -> Next code change
```

Continuous integration verifies changes frequently. Continuous delivery keeps a releasable artifact ready; continuous deployment automatically releases changes that pass policy. A useful pipeline builds once and promotes the same immutable artifact through environments, so production runs what was tested.

```yaml
stages:
  - test
  - build
  - deploy
```

The exact syntax varies by CI system; the important design is dependency and promotion flow, not a particular YAML format.

## Safe releases and rollback

I make deployment repeatable, version configuration, and keep a known-good release available. Health checks should test whether the service can serve useful traffic. A rollback is only safe if database changes remain compatible with both old and new application versions; destructive schema changes often need an expand-and-contract migration.

Use progressive delivery when impact warrants it: canary or blue/green rollout limits exposure, but requires clear success metrics and an automatic or practiced rollback path. Secrets belong in a secret manager or protected CI variables, not logs or plain workflow files.
