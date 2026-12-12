---
id: java-backend-jvm-runtime
topic: Java Backend
subconcept: JVM & runtime
order: 10
---
# Java backend — JVM & runtime

Java source is compiled into **bytecode**, then executed by a Java Virtual Machine (JVM). The JVM gives the same class-file model across operating systems while each JVM implementation handles machine code, memory, threads, and operating-system integration. “Write once, run anywhere” depends on compatible runtimes and dependencies; it does not erase OS differences.

## From source to a running service

```diagram
title: Java application execution
Java source -> Compiler (javac)
Compiler (javac) -> Bytecode and JAR
Bytecode and JAR -> JVM class loading
JVM class loading -> JIT compiled code
JVM class loading -> Heap objects
JVM class loading -> Garbage collector
```

The class loader locates and links classes. The JIT compiler can optimize frequently used bytecode while the service runs. Objects usually live on the heap; thread stacks hold method frames and local references. Garbage collection reclaims unreachable heap objects, but it cannot fix unbounded caches, retained listeners, or excessive allocation.

```bash
java -version
jcmd <pid> VM.flags
jcmd <pid> GC.heap_info
```

## Memory, threads, and production behavior

Heap sizing is one part of process memory. Metaspace, thread stacks, direct buffers, native libraries, and JVM overhead also consume memory, so a container limit must exceed the configured heap. A stop-the-world pause can affect latency even when average CPU use looks normal.

I investigate a JVM incident with evidence: heap/GC metrics, thread dumps, request latency, and container memory—not by reflexively raising `-Xmx`. Thread pools need bounded queues and explicit limits; unbounded work queues turn overload into growing memory use and delayed failures.
