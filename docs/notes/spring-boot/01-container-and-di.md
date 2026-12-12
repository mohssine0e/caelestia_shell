---
id: spring-boot-container-di
topic: Spring Boot
subconcept: Container & dependency injection
order: 10
---
# Spring Boot — Container & dependency injection

Spring Boot makes a Spring application easier to start and operate through auto-configuration, dependency management, and embedded-server support. Spring's **ApplicationContext** is the object container: it creates configured beans, connects their dependencies, and manages their lifecycle. Boot supplies sensible configuration when libraries are present, while still allowing explicit overrides.

## How a bean graph is assembled

```diagram
title: Spring startup and dependency injection
SpringApplication.run -> ApplicationContext
ApplicationContext -> Component scan
Component scan -> Bean definitions
Bean definitions -> Bean instances
Bean instances -> Constructor injection
ApplicationContext -> Embedded web server
```

Dependency injection means a class declares what it needs and the container supplies it. Constructor injection makes required dependencies visible, supports immutable fields, and lets a unit test create the class directly. A bean is an object managed by the context; a Java object is not automatically a bean just because it has an annotation somewhere nearby.

```java
@Service
class RegisterUser {
    private final UserRepository users;

    RegisterUser(UserRepository users) {
        this.users = users;
    }
}
```

## Auto-configuration and configuration

Auto-configuration is conditional: Boot checks the classpath, properties, and existing beans, then configures common infrastructure when appropriate. It reduces setup code but can obscure behavior. I inspect the condition report or effective configuration when an expected bean is missing or an unexpected default appears.

Keep environment-specific values outside code. Use typed `@ConfigurationProperties` for grouped settings, validate required values at startup, and provide safe defaults only when they are truly safe. Profiles select configuration sets; they should not become a substitute for managing secrets.
