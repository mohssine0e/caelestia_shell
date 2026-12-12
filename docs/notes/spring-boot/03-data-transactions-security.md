---
id: spring-boot-data-transactions-security
topic: Spring Boot
subconcept: Data, transactions & security
order: 30
---
# Spring Boot — Data, transactions & security

Spring integrations connect application code to persistence and security infrastructure, but annotations do not remove the underlying database and identity models. I need to know where a proxy starts a transaction, what principal is authenticated, and which authorization rule protects each operation.

## Transaction proxy and persistence

```diagram
title: Spring transaction boundary
Controller -> Spring proxy
Spring proxy -> Begin transaction
Begin transaction -> Service method
Service method -> Repository
Repository -> Database
Service method -> Commit or rollback
```

`@Transactional` is usually applied by an AOP proxy around a Spring-managed bean. Calls that bypass the proxy, including common self-invocation cases, may not activate the annotation. By default, unchecked exceptions trigger rollback; checked-exception behavior can be configured. Put the boundary around a use case, not each repository call, and avoid slow remote calls inside a database transaction.

## Security as a request pipeline

Spring Security's filter chain authenticates a request and applies authorization rules before the controller. Authentication answers “who is this?”; authorization answers “may this identity perform this action on this resource?” A URL-level rule is useful, but sensitive operations also need resource-level checks in the application layer.

For a stateless token API, validate issuer, audience, signature, and expiry; do not merely decode a JWT. For browser sessions, consider CSRF protection because browsers automatically attach cookies. Store secrets outside source control, use least-privilege database credentials, and test both allowed and denied access paths.

## Testing the application wiring

Use a plain unit test for domain behavior, a focused Spring slice for MVC or repository integration, and a full application test only when startup wiring itself matters. Tests using an in-memory database may differ from production SQL behavior; verify migrations, constraints, and locking against the production database family before relying on them.
