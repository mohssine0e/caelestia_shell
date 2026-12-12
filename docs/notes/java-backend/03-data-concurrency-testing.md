---
id: java-backend-data-concurrency-testing
topic: Java Backend
subconcept: Data, concurrency & tests
order: 30
---
# Java backend — Data, concurrency & tests

Most backend correctness bugs happen at boundaries: two requests race, a transaction covers the wrong work, or a test checks an implementation detail instead of behavior. I design around the consistency the use case needs, then test the observable contract.

## Transaction boundary

```diagram
title: A database-backed use case
HTTP request -> Application service
Application service -> Begin transaction
Begin transaction -> Read and validate state
Read and validate state -> Write database changes
Write database changes -> Commit transaction
Commit transaction -> HTTP response
```

A transaction groups database operations into one atomic unit according to the database's isolation rules. It does not make a remote HTTP call part of the same atomic commit. For cross-system work, use an explicit pattern such as an outbox: save the domain change and an outgoing event in one transaction, then publish it asynchronously.

## Concurrency and persistence

Optimistic locking detects conflicting updates using a version column; pessimistic locking holds database locks. Choose based on conflict frequency and latency, and keep transactions short. A uniqueness constraint is stronger than “check then insert” in application code because concurrent requests can both pass the check.

JDBC connections are limited resources. A connection pool controls concurrency to the database; increasing pool size without database capacity can worsen overload. Know where lazy ORM queries execute, and watch for N+1 query patterns when a list response loads related records one row at a time.

## Test the contract at the right boundary

- Unit tests exercise domain rules without starting a server or database.
- Integration tests verify persistence mappings, constraints, and transaction behavior against a real or compatible database.
- API tests verify HTTP status, validation, serialization, and security behavior.

Test failure cases and concurrent invariants, not only the happy path. A mocked repository can prove the service made a call, but it cannot prove that a database constraint or transaction behaves correctly.
