---
id: devops-observability-reliability
topic: DevOps Foundations
subconcept: Observability & reliability
order: 30
---
# DevOps — Observability & reliability

Observability is how I infer a system's internal state from its outputs. Logs explain individual events, metrics show aggregate behavior over time, and traces connect work across services. These signals support diagnosis; collecting them without questions, useful labels, or retention limits creates cost and noise.

## Follow a request through services

```diagram
title: Correlated telemetry path
Client request -> API service
API service -> Database
API service -> Downstream service
API service -> Structured logs and metrics
Database -> Service trace span
Downstream service -> Service trace span
Service trace span -> Trace backend
```

Attach a correlation or trace ID across service boundaries, but never use unbounded values such as user IDs as metric labels. A metric should help answer a defined question: request rate, error rate, and latency are common service-level signals.

## SLOs, alerts, and incident response

A **service-level indicator (SLI)** measures user-visible behavior; a **service-level objective (SLO)** sets a target over a window. An error budget is the tolerated unreliability implied by that target. Alert on symptoms that need action, such as sustained user-impacting latency or failures, rather than every internal fluctuation.

During an incident, reduce impact first, communicate ownership and status, then investigate with evidence. Afterward, record contributing conditions and concrete system changes. Blameless review is not lack of accountability: it focuses on making the system and process safer instead of stopping at “someone made a mistake.”
