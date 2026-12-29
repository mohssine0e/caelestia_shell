# Agent Guidelines (Quota & Token Saving)

Follow these rules strictly in this repository to minimize token usage and avoid wasted tool calls:

## 1. Do Not Build or Compile
- **Never** run `cmake`, `ninja`, `make`, or C++ plugin builds unless explicitly asked.
- **Shell reload is allowed**: you may reload `caelestia shell` (`caelestia shell restart`) when verifying QML changes, but do not take screenshots unless explicitly asked.
- **Hand off builds to the user**: when a change needs a C++ build or manual visual check, give the user the exact 1-line command to run themselves.

## 2. Never Dump Long Logs or Full Files
- **Logs**: Never read full log files (e.g. `log.qslog`, build logs). If checking logs is explicitly needed, filter with `rg` / `grep` and cap output (`| tail -n 20`). The live shell log is at `/run/user/$UID/quickshell/by-id/<id>/log.qslog`; `caelestia shell log` prints it.
- **Code reading**: Locate symbols first with `rg -n`, then read only the relevant slice (`<= 120` lines). Never read whole large files.
- **Git**: Use `git status -s` and `git diff --stat` before any `git diff`. Cap `git log` to `-n 10 --oneline`.

## 3. Minimal Tool Calls
- Batch independent searches/reads/edits in parallel.
- Do not re-read files or re-run commands whose output is already in context.
- Keep responses concise: lead with the file path, command, or answer.

## 4. Never Trigger Auth or Lock Flows
- Do not lock, unlock, or otherwise drive the lockscreen session, and do not
  trigger camera/PAM authentication, without asking first. These interrupt the
  user's work.
- `visaged` rate-limits face auth: 5 non-matches in 60 s locks the user out for
  5 minutes. A scripted lock attempt with nobody in front of the camera spends
  those attempts and breaks the user's next real unlock.
- Auth and camera behaviour can only be verified by the user. Read logs
  afterwards instead of reproducing the flow.

## 5. Commits
- Commit messages must contain **only the user's name** — never add `Co-Authored-By`, `Generated with Claude Code`, `🤖`, or any other AI/agent attribution/trailer.
- Write plain, conventional commit messages (`feat:`, `fix:`, `refactor:`, `chore:`). No emoji trailers.

## 6. Tests
- QML: `tests/run_qml_tests.sh` (needs a Qt6 `qmltestrunner`; Arch's Qt5 one
  in `/usr/bin` cannot load Qt6 modules, so the script checks `/usr/lib/qt6/bin`
  and rejects the Qt5 package).
- Python: `tests/run_python_tests.sh` (runs unittest from `tests/` with the
  repo root on `PYTHONPATH`, because several tests import `scripts.*`).
- Run both after touching `services/`, `utils/scripts/`, or `scripts/`.
  `modules/tasks/` has no automated tests; do not claim it is covered.
