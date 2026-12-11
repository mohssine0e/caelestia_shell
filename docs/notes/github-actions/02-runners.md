---
id: github-actions-runners
topic: GitHub Actions
subconcept: Runners
order: 20
---
# Runners & Execution Context

## Quick recall

- A runner is the machine that executes a job; each job gets its own workspace.
- Use GitHub hosted runners for managed, disposable execution; self hosted runners need your own maintenance and security controls.

A **runner** is the machine that executes a job. Each job gets a **fresh, isolated VM** (or container) and is destroyed after the job finishes.

```diagram
title: Runner Lifecycle
Job Queued -> Provision Runner
Provision Runner -> Checkout Repo
Checkout Repo -> Run Steps
Run Steps -> Destroy Runner
```

## GitHub-Hosted vs Self-Hosted

- **GitHub-hosted (`ubuntu-latest`, `macos-latest`, `windows-latest`)**: Clean VM per job, managed updates, billed per minute.
- **Self-hosted (`runs-on: self-hosted`)**: Your own server/VM, keeps local caches, requires your own security & cleanup.

> **Watch out:** Never run `pull_request_target` on untrusted forks with a self-hosted runner — it exposes your internal network and secrets.

```bash
# Watch a live workflow run from terminal
gh run watch

# List recent workflow runs
gh run list --limit 10
```
