---
id: java-backend-http-service-design
topic: Java Backend
subconcept: HTTP service design
order: 20
---
# Java backend — HTTP service design

An HTTP backend accepts a request, applies authentication and validation, runs domain behavior, accesses dependencies, and returns a response. The point of separating layers is to make business rules testable without coupling them to HTTP, databases, or framework details.

## Request path and boundaries

```diagram
title: Typical Java API request path
HTTP client -> Web server
Web server -> Controller
Controller -> Application service
Application service -> Domain model
Application service -> Repository
Repository -> Database
Application service -> HTTP response
```

The **controller** translates HTTP input and output. The **application service** coordinates a use case. The **domain model** owns business invariants. A **repository** hides persistence mechanics. These are boundaries, not mandatory classes for every endpoint; tiny CRUD services can stay simple while preserving clear ownership of rules.

```java
@RestController
@RequestMapping("/api/orders")
class OrderController {
    private final PlaceOrder placeOrder;

    @PostMapping
    ResponseEntity<OrderView> create(@Valid @RequestBody CreateOrder body) {
        OrderView created = placeOrder.execute(body);
        return ResponseEntity.status(201).body(created);
    }
}
```

## HTTP semantics and failure contracts

I use `GET` to read, `POST` to create or trigger a non-idempotent operation, `PUT` for replacement, and `PATCH` for partial change. A retry-safe operation should be idempotent: repeating it has the same intended effect. For a payment or order creation, an idempotency key can prevent a client retry from duplicating the business action.

Return stable error shapes and appropriate status codes: `400` for invalid input, `401/403` for authentication/authorization, `404` for absent resources, and `409` for a state conflict. Do not expose stack traces or secrets in client errors. Validate at the boundary, then enforce critical invariants again in the domain or database where concurrent requests can race.
