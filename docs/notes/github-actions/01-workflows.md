---
id: github-actions-workflows
topic: GitHub Actions
subconcept: Workflows
order: 10
---
# GitHub Actions — Workflows, Jobs & Runners

A **workflow** is an automated YAML pipeline stored in `.github/workflows/`. Every workflow reacts to an **event** (`on:`) and runs one or more **jobs** on **runners**.

## Quick recall

- `on:` chooses the trigger; `jobs` groups work; `steps` run commands or actions.
- Jobs run independently unless `needs` orders them. Use artifacts to pass files between jobs.

```diagram
title: GitHub Actions Execution Flow
Event (push / PR) -> Workflow (.yml)
Workflow (.yml) -> Job 1: Lint
Workflow (.yml) -> Job 2: Test
Job 1: Lint -> Runner (ubuntu-latest)
Job 2: Test -> Runner (ubuntu-latest)
```

## Useful CLI Commands

```bash
gh workflow run ci.yml
gh run watch
```

## Key Concepts

- **Event (`on:`)**: Triggers the workflow (`push`, `pull_request`, `workflow_dispatch`).
- **Job**: Runs on its own fresh runner VM in parallel by default.
- **Step**: A shell command (`run:`) or reusable action (`uses:`) inside a job.
- **Needs (`needs:`)**: Forces one job to wait for another job to succeed.

> **Watch out:** Jobs do **not** share a filesystem by default. Use `actions/upload-artifact` and `actions/download-artifact` to pass build outputs between jobs.

## Minimal CI Workflow

```yaml
name: CI
on:
  push:
    branches: [main]
  pull_request:

jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: npm ci && npm run lint

  test:
    needs: lint
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: npm test
```
