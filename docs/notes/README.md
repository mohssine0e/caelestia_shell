# Markdown lessons

The Notes HUD opens each course to a tree of its lessons and Markdown section headings. Select a lesson to read it, or select a section to jump there. The tree is rebuilt from the files after edits and refreshes while the window is open. Each course has a `course.json` manifest and one Markdown file per subconcept. The HUD discovers lesson files with this frontmatter:

```yaml
---
id: stable-unique-id
topic: Kubernetes
subconcept: Pods
order: 20
---
```

Start with a plain definition and explain why the concept exists, how its parts fit together, and how an engineer uses it. Organize the explanation into focused `##` sections. Avoid a separate quick-recall or summary section; keep each fact in the section where it belongs. Use normal language-tagged fences such as `bash` for standalone commands. Add a `diagram` fence only when an architecture, dependency, or flow is clearer visually; keep each diagram focused.

The index is the outline of the lesson itself: `##` headings are sections and `###` headings are nested topics. Keep each heading short (preferably under 50 characters), specific, and useful without a preview sentence. Use `###` only when there is actual content beneath it. Do not use generic headings such as “Key Points,” add index-only prose, or cut labels with ellipses. Editing, adding, or removing a heading updates the index automatically.

For a related set of shell commands, use one `toolcard` fence so the commands share a compact card. Put everyday commands before troubleshooting and rare checks. The object may have `title` and `description` strings and must have a non-empty `commands` array. Omit the title when the section heading already names the task. Each item needs a `cmd` string and may include a brief `desc` string; avoid repeating the heading in the description. `command` and `description` are accepted aliases for `cmd` and `desc` when reading existing cards. Use regular language-tagged code fences for code examples and scripts.

```toolcard
{
	"title": "Inspect pods",
	"description": "Check what is running in the current namespace.",
	"commands": [
		{ "cmd": "kubectl get pods", "desc": "List the pods." },
		{ "cmd": "kubectl describe pod <name>", "desc": "Inspect one pod in detail." }
	]
}
```

**AI generate topic** creates a course folder, manifest, and ordered lessons with a diagram and a code or command example. **Ask AI** sends the active lesson and your question. It answers questions directly and, when you explicitly request a file change, can propose an addition, replacement, or removal for one-click review. **Fill gaps** sends the active lesson and its sibling lessons, then proposes a missing warning/example or a new subconcept file. Proposals stay pending until accepted; you can dismiss or undo them. Manual edits save directly to the active Markdown file.

Courses: DevOps Foundations, GitHub Actions, Java Backend, Kubernetes, Linux Systems, and Spring Boot. A practical learning path is Linux → Java Backend → Spring Boot → DevOps Foundations → Kubernetes / GitHub Actions. Add a file with a unique `id` and a new `subconcept` to extend a topic; `order` sets its position in the subconcept row. Super+/ captures remain in SQLite and appear as a read-only Markdown **Captures → Inbox** lesson. That archive is generated under the local data directory, stays outside Git, and is never sent to AI by the lesson actions.
