---
id: spring-boot-web-request-lifecycle
topic: Spring Boot
subconcept: Web request lifecycle
order: 20
---
# Spring Boot — Web request lifecycle

Spring MVC maps an HTTP request to a controller method, converts and validates input, invokes application logic, then serializes a response. Understanding this path helps me decide where routing, validation, security, transaction boundaries, and error mapping belong.

## From socket to response

```diagram
title: Spring MVC request flow
HTTP connection -> Servlet container
Servlet container -> DispatcherServlet
DispatcherServlet -> Handler mapping
Handler mapping -> Controller
Controller -> Application service
Application service -> Response object
Response object -> HTTP message converter
HTTP message converter -> HTTP response
```

The `DispatcherServlet` is Spring MVC's front controller: it dispatches requests to matching handlers. Argument resolvers and message converters bind HTTP data to Java values. Validation runs when requested by annotations such as `@Valid`; exception handlers can translate known failures into a consistent API error response.

```java
@RestController
@RequestMapping("/api/products")
class ProductController {
    @GetMapping("/{id}")
    ProductView find(@PathVariable UUID id) {
        return products.find(id);
    }
}
```

## Middleware, errors, and boundaries

Servlet filters run around the servlet chain; Spring MVC interceptors run around handler execution. Use filters for cross-cutting HTTP concerns such as request IDs or security integration, and keep business policy in application/domain code. Avoid putting database transactions or domain decisions in controllers.

`@ControllerAdvice` can map domain exceptions to HTTP responses centrally. Be deliberate about whether an exception is a client error, a missing resource, a conflict, or an unexpected server failure. Return a stable error code/message while logging diagnostic details safely on the server.
