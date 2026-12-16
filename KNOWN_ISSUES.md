# Known issues

This is the current list of confirmed issues deferred while the setup is in development. Keep each entry's status, evidence, and completion check up to date. Older investigation notes are in [`audits/`](audits/).

## P1 — Lock can be released without authentication

**Status:** Fixed and closed on 2026-12-15 in `ee4c10f6`.

**Scope:** A local process with access to the current user's Quickshell IPC can release the lock. No remote path has been demonstrated.

**Evidence:** [`modules/lock/Lock.qml`](modules/lock/Lock.qml) exposed public shortcut and IPC unlock handlers. [`modules/lock/LockSurface.qml`](modules/lock/LockSurface.qml) handles their unlock signal by clearing the locked state. In a controlled live check on 2026-12-15, the lock state changed from `true` to `false` through `ipc call lock unlock` without a successful PAM authentication.

**Fix:** Removed the public `unlock` shortcut and the `lock.unlock` IPC function. The Quickshell IPC surface now offers only `lock` and `isLocked`; unlocking through the password/face path happens in [`modules/lock/Pam.qml`](modules/lock/Pam.qml), where `SessionManager.unlockRequested()` is called only after `PamResult.Success`.

**Residual (not fixed by that commit):** `SessionManager.unlockRequested()` is still reachable from two other places, neither gated on PAM: an idle timeout whose action is `unlock` ([`daemons/IdleMonitors.qml`](daemons/IdleMonitors.qml) line 40), and logind's session `Unlock` D-Bus signal, which [`plugin/src/Caelestia/Services/sessionmanager.cpp`](plugin/src/Caelestia/Services/sessionmanager.cpp) forwards as `unlockRequested`. Both require the ability to signal the session from outside the lock. The shipped idle defaults use only `lock`, `dpms off` and `suspendThenHibernate`, so the first is unreachable unless a config sets `idleAction: "unlock"`.

**Verification:** With the session locked, `ipc call lock unlock` returns `Function not found` and the session stays locked. Password unlock and Visage face unlock were both confirmed working in normal use after the change.

See also the [earlier security audit](audits/2026-11-12-setup/09-privacy-and-security.md).

## Recording future issues

Add a dated entry with a priority, status, affected files, observed behavior, and a concrete completion check. Mark an issue resolved only after verifying its fix.
