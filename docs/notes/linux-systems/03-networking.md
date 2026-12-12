---
id: linux-networking
topic: Linux Systems
subconcept: Networking & sockets
order: 30
---
# Linux — Networking & sockets

A **socket** is a kernel-managed communication endpoint. A server binds a socket to an address and port, then listens; a client resolves a name, connects, and exchanges bytes. TCP provides an ordered byte stream, while UDP sends independent datagrams without TCP's delivery guarantees.

## From a name to a server process

```diagram
title: Client connection path
Application -> DNS resolver
DNS resolver -> Server IP address
Application -> TCP connection
TCP connection -> Server listening socket
Server listening socket -> Application handler
```

DNS resolution and the network connection are separate steps. A correct IP does not prove the route, firewall, TLS certificate, or application is healthy. A server port is local to a network namespace; the same port number can be bound independently in another namespace.

```bash
ip address
ip route
ss -lntp                       # TCP listeners and owning processes
getent hosts example.com       # system name-service lookup
curl -v https://example.com   # DNS, connect, TLS, and HTTP evidence
```

## Troubleshoot by layer

I test in order: name resolution, route, port reachability, TLS, then application response. `Connection refused` often means the destination is reachable but no process accepts that port; a timeout points toward filtering, routing, or an unresponsive peer. These are clues, not proofs.

In a service deployment, compare the process's bind address with the container or host interface. Binding only to `127.0.0.1` makes a service reachable from its own network namespace, but usually not from other machines. Expose only required ports and verify firewall rules at each boundary.
