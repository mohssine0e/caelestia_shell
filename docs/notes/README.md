# Markdown lessons

The Notes HUD displays Markdown courses only. Each course has a `course.json` manifest and one Markdown file per subconcept. The HUD discovers lesson files with this frontmatter:

```yaml
---
id: stable-unique-id
topic: Kubernetes
subconcept: Pods
order: 20
---
```

Start with a short explanation, then add `## Quick recall` for the facts you want to find later. Put deeper reasoning, examples, code fences, and optional `diagram` fences in later sections. The HUD's **Quick recall / Full lesson** switch reads both views from the same file.

**AI generate topic** creates a course folder, manifest, and ordered lessons with a diagram and a code or command example. **Ask AI** sends the active lesson and your question. It may answer without proposing changes; a useful addition can be appended to the file with one click. **Fill gaps** sends the active lesson and its sibling lessons, then proposes a missing warning/example or a new subconcept file. Proposals stay pending until accepted; you can dismiss or undo them. Manual edits save directly to the active Markdown file.

Existing courses: GitHub Actions (Workflows, Runners) and Kubernetes (Overview, Pods, Deployments, Services, Images, Inspect & debug). Add a file with a unique `id` and a new `subconcept` to extend a topic; `order` sets its position in the subconcept row. Super+/ captures remain in SQLite and appear as a read-only Markdown **Captures → Inbox** lesson. That archive is generated under the local data directory, stays outside Git, and is never sent to AI by the lesson actions.
