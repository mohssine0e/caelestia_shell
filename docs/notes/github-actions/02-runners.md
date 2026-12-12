---
id: github-actions-runners
topic: GitHub Actions
subconcept: Runners
order: 20
---
# Runners & Execution Context

A **runner** is the machine that executes a job. GitHub-hosted jobs normally get a fresh runner environment; a self-hosted runner is managed by its owner and may persist between jobs. I treat those two isolation and cleanup models differently.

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
