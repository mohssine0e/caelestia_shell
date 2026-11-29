# Agent Guidelines (Quota & Token Saving)

Follow these rules strictly in this repository to minimize token usage and avoid wasted tool calls:

## 1. Do Not Build or Compile
- **Never** run `cmake`, `ninja`, `make`, or C++ plugin builds unless explicitly asked.
- **Shell reload is allowed**: you may reload `caelestia shell` (`caelestia shell -k ; sleep 1.5 ; caelestia shell -d`) when verifying QML changes, but do not take screenshots unless explicitly asked.
- **Hand off builds to the user**: when a change needs a C++ build or manual visual check, give the user the exact 1-line command to run themselves.

## 2. Never Dump Long Logs or Full Files
- **Logs**: Never read full log files (e.g. `log.qslog`, build logs). If checking logs is explicitly needed, filter with `rg` / `grep` and cap output (`| tail -n 20`).
- **Code reading**: Locate symbols first with `rg -n`, then read only the relevant slice (`<= 120` lines). Never read whole large files.
- **Git**: Use `git status -s` and `git diff --stat` before any `git diff`. Cap `git log` to `-n 10 --oneline`.

## 3. Minimal Tool Calls
- Batch independent searches/reads/edits in parallel.
- Do not re-read files or re-run commands whose output is already in context.
- Keep responses concise: lead with the file path, command, or answer.
