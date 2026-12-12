---
id: linux-processes-services
topic: Linux Systems
subconcept: Processes & services
order: 10
---
# Linux — Processes & services

Linux runs programs as **processes**: isolated execution contexts with a PID, credentials, open file descriptors, memory, and scheduling state. A process may create child processes with `fork` and replace their program with `exec`; a shell command is therefore a process tree, not a single opaque action.

## From boot to a service

```diagram
title: Linux boot and service supervision
Firmware -> Bootloader
Bootloader -> Linux kernel
Linux kernel -> systemd PID 1
systemd PID 1 -> Service process
Service process -> Listening socket
```

The kernel initializes hardware and starts the first userspace process. On most modern distributions, `systemd` is PID 1: it starts units, tracks their state, restarts configured services, and coordinates shutdown. A **service** is a supervised process with policy around startup, dependencies, logs, and restart behavior.

```bash
ps -ef                         # process snapshot
systemctl status sshd          # service state and recent logs
journalctl -u sshd -b --no-pager
systemctl restart sshd         # privileged action on most systems
```

`systemctl enable` configures startup at boot; `start` affects the current boot. They are separate operations. Use `systemctl cat name.service` to inspect the unit and its drop-ins before changing behavior.

## Signals, exit status, and diagnosis

Signals request that a process change state. `SIGTERM` asks it to stop and clean up; `SIGKILL` cannot be caught and should be the last resort. A parent usually observes a child's exit status, which scripts use to decide whether a step succeeded.

```bash
pgrep -a java                  # find matching process and command
kill -TERM <pid>               # request graceful shutdown
systemctl show app.service -p MainPID,ExecMainStatus,Restart
```

I trace a failed service from unit configuration to process status to journal output, then check its dependencies and listening ports. A process can be active while the application is unhealthy, so service state alone is not a readiness check.
