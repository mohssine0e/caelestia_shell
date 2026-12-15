# Known issues

This is the current list of confirmed issues deferred while the setup is in development. Keep each entry's status, evidence, and completion check up to date. Older investigation notes are in [`audits/`](audits/).

## P1 — Lock can be released without authentication

**Status:** Fixed on 2026-12-15 in `ee4c10f6`. Re-verified the next time the lock screen is used for real.

**Scope:** A local process with access to the current user's Quickshell IPC can release the lock. No remote path has been demonstrated.

**Evidence:** [`modules/lock/Lock.qml`](modules/lock/Lock.qml) exposed public shortcut and IPC unlock handlers. [`modules/lock/LockSurface.qml`](modules/lock/LockSurface.qml) handles their unlock signal by clearing the locked state. In a controlled live check on 2026-12-15, the lock state changed from `true` to `false` through `ipc call lock unlock` without a successful PAM authentication.

**Fix:** Removed the public `unlock` shortcut and the `lock.unlock` IPC function. Unlock remains available only through the authenticated path in [`modules/lock/Pam.qml`](modules/lock/Pam.qml), where `SessionManager.unlockRequested()` is called only after `PamResult.Success`.

**Verification:** With the session locked, `ipc call lock unlock` returns `Function not found` and the session stays locked.

**Still open:** Confirm that password and face authentication both still unlock in normal use. Automated checking cannot cover this — a human must authenticate.

See also the [earlier security audit](audits/2026-11-12-setup/09-privacy-and-security.md).

## Recording future issues

Add a dated entry with a priority, status, affected files, observed behavior, and a concrete completion check. Mark an issue resolved only after verifying its fix.
