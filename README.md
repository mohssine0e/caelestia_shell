# caelestia — my Caelestia shell fork

This is my personal build of the [Caelestia](https://github.com/caelestia-dots/shell)
Quickshell desktop shell for Hyprland. It started as a clone of upstream and still merges
it, but most of the daily-use surface is now custom: a floating reading assistant with a
memory system, a notes and Markdown-lesson workspace, tasks with habits and a focus timer,
a lyrics pipeline with desktop visualisers, and a lock screen that authenticates through
PAM (Visage face, fingerprint, password).

The shell is QML modules plus a compiled Qt6 QML plugin, with Python standard-library
scripts behind the assistant, memory engine, notes, lyrics and transcription. The one
exception is text-to-speech: `assistant_tts.py` imports edge-tts and runs under
`~/piper-venv`. Nothing here runs as a service; the scripts are invoked from QML over
stdin/stdout.

Configuration lives in `~/.config/caelestia/shell.json` (per-monitor overrides in
`~/.config/caelestia/monitors/<monitor>/shell.json`); the typed keys are declared under
`plugin/src/Caelestia/Config/`. Assistant settings live in
`~/.config/caelestia/assistant.json`. This document describes what this fork adds and
changes; the shell's own modules keep their usual defaults.

## What's custom here

### Assistant HUD

A single floating window, toggled anywhere with `Super+H`, built for reading and learning
rather than chat. It captures the primary selection or the clipboard, or takes pasted
text, and streams an answer from the configured provider (Gemini, with Groq as the
fallback). Selection-only actions (Explain, Translate and the other popup actions) always
try Groq first when both keys exist. Capture needs the paste button on the snippet card
enabled; it starts off. If both providers fail, the HUD shows the error with Retry and,
when there was no selection, a Capture clipboard button.

- Preset actions on keys `1`–`5`: Translate, Explain, TL;DR, Rephrase, Examples. Key `6`
  (or the Ask chip) binds the question bar to the current selection; `Enter` runs the
  recommended action, `Ctrl+Enter` sends a free-form question. A free-form question also
  works with no selection.
- `Super+H` again closes the HUD; `Esc` backs out one level at a time (popup, profile
  editing, history/memory/profile view, question input, then the window).
- Answers stream in and render Markdown. Selecting text inside an answer opens an inline
  popup with Explain, Translate, save to Notes, Copy, and a streamed result panel (capped
  at 4,000 characters).
- Per-answer actions: speak the answer, save it as a memory card, copy it. `Ctrl+C` copies
  the selection, or the whole answer when nothing is selected. `Alt+S` saves the answer as
  a memory card directly.
- Text-to-speech uses edge-tts through a local venv, played with mpv and falling back to
  pw-play then espeak-ng.
- History keeps whole conversations (`chats.json`), not isolated answers: search by title,
  content or tag, filter by tag or stars, rename, pin, delete, export a chat to Markdown
  through `wl-copy`, and start a new chat with `Ctrl+N` or `Ctrl+L`.
- Memory is a set of knowledge, fact and context cards with a mastery status and due
  count. A card can be edited, deleted, enriched, or have a trap removed. Practice opens
  a due card or a daily Gauntlet: the AI generates questions, grades typed answers, and a
  pass at 0.85 or above promotes the card and schedules the next review with SM-2.
- Distillation is not local: recent history is sent to the configured AI provider, which
  proposes cards, each shown with its source excerpt and accepted or dismissed by you.
  Nothing is added to memory silently.
- The profile view has two tabs. AI Engine & Keys sets the provider, API keys and the
  prompt truncation limit (12k/50k/100k/200k). Developer Dossier holds the environment,
  languages, style, bilingual notes and free-form instructions that are injected into the
  prompt, plus a read-only view of the learner model's weakest domains and top blindspots.
- A Personal context toggle in the footer excludes the profile, learner model, workspace and
  memory injection from prompts. It is a per-session switch; the stored memory is untouched.

The `assistant` IPC target exposes `trigger`, `toggle`, `setView`, `toggleNotes` and
`startGauntlet`. The HUD has its own reference in
[`modules/assistant/README.md`](modules/assistant/README.md).

### Notes and lessons

`Super+Shift+/` opens the Notes window, documented below.

### Display projection picker

`Super+P` opens a Windows-style projection picker. It detects the external monitor and
offers PC screen only, Duplicate, Extend and Second screen only. The menu preselects the
currently detected mode, and arrows plus `Enter` apply a mode (the selection also applies
itself after a 1.4 s pause). The `project` IPC target exposes `toggle`, `cycle` and
`status`.

### Voice typing

`Super+Alt+V` (or `Super+Shift+V`) toggles a one-shot voice input: `pw-record` captures,
Groq or Gemini transcribes, the previously focused window is restored and the text pasted.
The binding lives in the Hyprland config outside this repository.

### Bar, dashboard and tools

The dashboard has tabs for Dashboard (user, uptime, clock, calendar and timer),
Tasks, Media, Performance and Prayer.
The shell also includes
the launcher, notifications, OSD, session menu, sidebar, utilities drawer and nexus settings
hub. Wallpaper and colour scheme come from the `caelestia` CLI, which writes a dynamic
Material 3 palette to `~/.local/state/caelestia/scheme.json`.

#### Shell performance

Open **Dashboard → Performance** and expand **Shell** for main-thread, rendering
and worker CPU usage. The graph shows up to one minute of samples, taken every
two seconds while the tab is open. CPU is per core. Memory is the resident size
of the shell process, shared by QML modules. Recognised direct helpers such as
lyrics and notes scripts appear separately while running. Short jobs can finish
between samples.

#### Notification history

The sidebar folds identical previews into a single row with a repeat count.
Expand the group to see each original and its actions. The **1h** button pauses
popups from that app until you select **Resume**, an hour passes or the shell
restarts. **Resume all** also works after clearing history.

Each app can show three ordinary popups per ten seconds. Identical popups
show once per 30 seconds. Other messages still go to history under its usual
retention limits. Critical alerts bypass these per-app rules. Do Not Disturb,
the open sidebar and fullscreen preferences still apply.

## Lock screen and authentication

The lock screen is a Wayland session lock (`WlSessionLock`). It shows a blurred live
screencopy (or the wallpaper), a greeting by time of day, date, profile picture, Wi-Fi and
battery status, and a now-playing pill whose play/pause works while locked.

Authentication uses PAM:

- Face recognition through Visage is the primary method (`faceAuthProvider: "Visage"`; the
  provider also supports Howdy). It never scans on lock: a deliberate `Super+L`, a lock
  from an idle timeout, and a lock before sleep all leave the camera alone, because
  scanning on departure either unlocks the screen the user just locked or spends the
  three attempts while nobody is in frame. It scans when the user arrives instead — on
  wake when `triggerFaceAuthOnWake` is set, on `Enter` with an empty password, and on a
  click of the face icon, which shows one dot per remaining attempt. Typing a password
  aborts an active scan.
- Fingerprint through fprintd is optional (`enableFprint`; currently off in my config).
- Password always works. Errors and faillock messages appear as a single hint under the
  input, the border turns red and shakes on a failed password, and a caps-lock badge and
  the current keyboard layout are shown.

Unlocking happens on a successful PAM result. There is no unlock shortcut and no
`lock.unlock` IPC function; `ipc call lock lock` and `ipc call lock isLocked` are the only
lock functions. Two non-PAM release paths still exist in code, both requiring the ability
to signal the session from outside the lock: an idle action configured as `unlock`
(`daemons/IdleMonitors.qml`), and logind's session `Unlock` signal
(`plugin/src/Caelestia/Services/sessionmanager.cpp`), which `Lock.qml` turns into the same
unlock. On this machine's config neither is reachable: the idle defaults only use `lock`,
`dpms off` and `suspendThenHibernate`. The power button in the corner arms a shutdown that
requires the same authentication before it runs. `KNOWN_ISSUES.md` records the earlier
unauthenticated IPC path and its fix.

Media keys, and `Super+End` / `Super+Shift+End` for play/pause and stop, work on the lock
screen; `playerctl` is the fallback when no shell player is active.

## Media and lyrics

Lyrics are fetched per track and shared by the desktop lyrics overlay and the dashboard
media tab. The first matching word-timed result takes priority over line-only lyrics.

- For Aeri playback, Better Lyrics first checks the local `ytm-rs/lyrics_cache` in
  the XDG data directory. It uses the song metadata in `ytm-rs/history.db` read-only
  to distinguish album recordings from video thumbnails. It checks once more after
  five seconds if Aeri is still loading timings.
- For any MPRIS player, including Brave and Spotify, `scripts/rich_lyrics.py` checks
  [Unison](https://github.com/better-lyrics/unison) for TTML or enhanced LRC, then
  NetEase for YRC. The lookup sends song and artist metadata and uses the runtime to
  check matches. It needs no Aeri installation or API key. Existing line-only lyrics
  stay visible while the desktop looks for better timing.
- The regular lookup tries Better Lyrics TTML and QQ/QRC (an API key unlocks uncached
  queries), with LRCLIB underneath using AI metadata guesses to bridge naming differences
  and a web plain-lyrics fallback.
- The C++ backend, whose Auto chain is local `.lrc` files, then LRCLIB, then NetEase Cloud
  Music. The backend can be pinned from nexus settings.

Local lyrics are read from `paths.lyricsDir` (default `~/Music/Lyrics`). Requests are
debounced and stale replies discarded. The 15 most recently used results stay in memory.
Older lyrics remain in the on-disk cache. A fast TTML match skips the extra provider
process. In Auto mode the C++ backend checks local files and restores preferences
immediately, then waits up to 1.5 seconds for the main lookup before going online.
Call `Lyrics.requestCandidates()` when opening a provider picker.

The desktop overlay staggers the previous, current and upcoming lines as playback advances.
For word timings, the `LyricsRenderer` component caches shaped glyphs and uses a shader to
light the sung strokes. Timed syllables control the sweep within a word, including pauses.
Longer notes gradually gain emphasis. Letters move independently where the script allows it. Arabic stays
joined. The overlay uses the QML word sweep on software rendering or older plugins. With
translation enabled, the translation moves with its original line. Instrumentals, long intros
and unsynced tracks show dancing notes. Timing offset is per track: `+/-50 ms` fine
buttons, a `+/-5 s` slider snapped to 50 ms, coarse `+/-2 s` buttons once the offset passes
5 s, a signed millisecond readout and a reset. Speed-labelled tracks (slowed, sped up,
nightcore) get an automatic timing scale unless you lock one.

The visualisers are fed by cava over PipeWire, with capture reference-counted so it only
runs while something is watching. The background visualiser draws mirrored bars on both
halves of the screen, keeps a configurable gap clear for the lyric line, and fades with
playback; it can hide while a tiled or fullscreen window covers the desktop. The dashboard
media tab draws a rotating cookie-shaped cover with a radial spectrum around its edge. Both
respect per-screen Lyrics and Visuals toggles, and the bar count is configurable from 10 to
120 in nexus settings.

## Tasks

`Super+Alt+T` opens the tasks popout. It has two pages, Tasks and Daily, switched with `Q`
when no text field has focus.

Capture syntax works in every capture and rename field:

- `!https://…` or a bare URL sets a link; `https://` is added when no scheme is given.

`/` focuses capture. `F2` renames the selected row, `Enter` or `Space` toggles it, and the
arrow keys move through task headers, subtasks and nested children (`Right` to drill in,
`Left` or `Esc` to retract a level). Rows support copy, open link, edit, add subtask and a
two-click delete. Parents derive their completion from their subtasks. The Daily page adds
build/avoid habits with per-day completion, a current streak flame and a best-streak
trophy; the habit day rolls over at 02:00 rather than midnight. The Tasks page also has a
grouped daily-focus scratchpad.

## Timer

`Super+J` toggles the floating timer HUD. The Dashboard tab offers a 35-minute work
timer, a 5-minute break and a stopwatch. The timer runs independently of Tasks.
Work sessions enable do-not-disturb and suppress suspend and hibernate. When a phase
ends, the display wakes, a chime plays and a notification announces the next phase.

The shell saves timer changes to `timer_session.json` in its state directory. Running
stopwatches include time spent restarting the shell. Paused stopwatches stay paused.
The stopwatch animation stops when both the dashboard timer and HUD are hidden.

## Notes

Notes and courses are Markdown files only. There is no database.

`~/.local/share/caelestia/notes/` holds:
- `lessons/<course>/*.md`: courses are folders, lessons are files.
- `inbox/*.md`: draft notes, one file per note.
- `.pending/*.patch`: AI suggestions waiting for accept or dismiss.
- `archive/`: trash, backups and organized captures (moved, not deleted).

`Super+Shift+/` opens the Notes window. It has course tabs, lesson tabs, a topic index,
a reader and a search bar. Press the note button to write or paste Markdown in the
"New note" editor and save it. The note goes to the Drafts tab. Right after the save,
the AI runs Tidy and shows a readable suggestion in Drafts.
Press Record in the editor to speak a note. Press Stop and write to add the speech as text.
The speech uses the same transcription as voice typing (`scripts/notes_voice.sh`).
The Drafts tab lists draft notes and their suggestions. Press Organize on a note
to ask the AI where it belongs: it reads the note and the course/lesson titles, then
makes up to 3 suggestions (add to a lesson, new lesson, or new course).
Each suggestion shows its title and the proposed text, with Accept and Dismiss buttons.
Suggestions for an existing lesson show at the bottom of that lesson. Suggestions for
new lessons, tidy and merge show in Drafts. Accept applies the edit and moves the draft
to `archive/captures/`; Dismiss deletes the suggestion and keeps the draft. A suggestion
from an older file state is rejected, never forced. Accept saves the old lesson text under
`archive/backups/` first. Press Find duplicates in Drafts to group notes on the
same topic. Merge makes one merged note suggestion for review and archives the other
notes when you accept it.

The reader shows the Markdown, has Edit mode on the raw Markdown, and Delete with a confirm
click (the file moves to `archive/trash/`; there is no restore button). Saving refuses a lesson
whose revision changed since it was opened, a changed lesson id, or content over 200,000
characters.

The reader has AI tools, and all edits show as readable suggestions for review:
- **Summary**: after each save, the AI proposes a `> **Summary:**` line under the title.
  The Summary button makes it on demand. Review it at the bottom of the lesson.
- **Links**: the AI suggests up to 4 related lessons. Add link proposes a `related:` line.
- **Cards**: the AI makes 3 to 5 study cards. They are saved in `study/<lesson-id>.json`.
  Click a card to show its answer.
- **Quiz**: it asks the study cards one by one. Show the answer, then mark it right or
  wrong. The score is saved in `study/<lesson-id>.json`. Cards with more wrong answers
  than right answers move to the front, and the card list marks them as weak cards.
- **Ask**: ask a question about the open lesson. The AI answers from this lesson only
  and does not edit the note.

The "Notes" button in the Assistant HUD saves the selected text as one draft note.

## Development

The QML plugin builds with CMake and Ninja. `fresh_build.sh` wipes the build directory,
configures Release with prefix `/`, builds with all cores, and sudo-installs. `.envrc`
instead sets up a Nix devshell with clang/clazy and a RelWithDebInfo build, exporting
`QML_IMPORT_PATH` to `build/qml`. `shell.qml` hard-codes `QML_IMPORT_PATH` to this checkout's
`build/qml`.

```bash
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
ninja -C build
```

Configuration derives the version from `git describe --tags --abbrev=0`. If the nearest tag
is not numeric, pass `-DVERSION=` explicitly, as CI does.

Run the shell with `caelestia shell start -d` (or `qs -c caelestia -n -d`). Reload with
`caelestia shell restart`.

Tests:

```bash
tests/run_qml_tests.sh    # Qt6 qmltestrunner; Arch's Qt5 runner in /usr/bin cannot load Qt6 modules
tests/run_python_tests.sh # unittest discovery over tests/
node tests/lyrics_logic.test.js
```

After rebuilding the components plugin, run the native clock and visualizer checks with
`QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$PWD/build/qml" /usr/lib/qt6/bin/qmltestrunner -input tests/native`.

The standard QML suites cover lyrics, timer state and prayer logic. The Python suite covers the notes backend, lessons,
lyrics lookup/cache/metadata, the memory engine, assistant payload/context building, facts,
calendar and voice typing; it draws on 24 `test_*.py` files. Nothing exercises
`modules/tasks`, the lock, or the project menu. Run both suites after touching `services/`
or `utils/scripts/`; for `modules/tasks/` the only check is manual. `AGENTS.md` holds the
working rules for agents in this repository (no builds unless asked, no full log dumps,
never drive lock/PAM/face auth).

`docs/` holds local design records (`docs/*` is gitignored, so they are not tracked);
`audits/` holds dated tracked audits; `KNOWN_ISSUES.md` records confirmed issues with
status and verification; `COLOR_SYSTEM.md` explains the dynamic Material 3 palette and the
rules for using roles instead of hex values.

## Tracking upstream

This fork merges [caelestia-dots/shell](https://github.com/caelestia-dots/shell) and keeps
the upstream installation, Nix packaging and configuration reference valid. It is not
upstream, and upstream support channels do not apply to the custom modules here. When
reporting a bug in the custom code, report it against this repository.

The compiled plugin, QML modules and the shell runtime depend on
[Quickshell](https://quickshell.outfoxxed.me) and [Hyprland](https://hypr.land).

## Credits

The shell, its design and the original modules are by
[caelestia-dots](https://github.com/caelestia-dots). Quickshell is by
[@outfoxxed](https://github.com/outfoxxed). Hyprland is by its contributors. Upstream's
credit to [@end_4](https://github.com/end-4) and
[Axenide/Ax-Shell](https://github.com/Axenide/Ax-Shell) for inspiration still applies.
