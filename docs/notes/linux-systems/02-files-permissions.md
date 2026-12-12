---
id: linux-files-permissions
topic: Linux Systems
subconcept: Files & permissions
order: 20
---
# Linux — Filesystems, ownership & permissions

Linux presents files, directories, devices, and many kernel interfaces through a single directory tree rooted at `/`. A filesystem is mounted into that tree; a path describes a location, while a file descriptor is the process's open handle to an object. This model lets programs use a common interface for very different resources.

## Identity and access checks

Every process has user and group credentials. For a regular file, the kernel checks owner, group, and other permission bits; directories need execute permission to traverse. `rwx` on a directory means list names, create/remove entries subject to other checks, and traverse/search it—not read every file inside.

```bash
id
namei -l /var/lib/myapp/config.yml   # inspect each path component
stat /var/lib/myapp/config.yml
chmod 640 config.yml                 # owner rw, group r, others none
chown myapp:myapp config.yml
```

The leading `6` in `640` is owner `rw-` (4+2), `4` is group `r--`, and `0` is no access. ACLs can add per-user rules. `sudo` runs a command with elevated privileges according to policy; it does not make unsafe file ownership a good design.

## Mounts, links, and persistent state

```diagram
title: Linux path and mounted storage
Process file descriptor -> Virtual filesystem (VFS)
Virtual filesystem (VFS) -> Root directory tree
Root directory tree -> Mounted filesystem
Mounted filesystem -> Block device or network storage
```

The VFS lets applications call familiar operations while the mounted filesystem handles the actual storage format. A container can see a different mount namespace and root tree, even though it shares the host kernel. A symbolic link stores another path; a hard link is another directory entry for the same inode on one filesystem.

I separate configuration, logs, runtime state, and durable application data because they have different backup, permission, and cleanup needs. Before deleting or changing a path, I check whether it is a mount point and whether a service owns the data.
