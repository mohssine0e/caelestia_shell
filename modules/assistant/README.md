# Assistant HUD

A floating reading and learning companion for this shell. `Super+H` toggles it from
anywhere; the same window switches between the assistant, history, memory and profile
views.

## Capture and answering

The snippet card takes the primary selection or clipboard (`wl-paste -p`, falling back to
`wl-paste`), or text pasted by hand. Only text is captured. Auto-capture is off by default;
the paste button on the card turns clipboard listening on and off for the session.

The snippet is sent to `scripts/assistant_api.py` over a JSON line on stdin, and the answer
streams back as JSON start/chunk/done/error events. The configured provider is tried first
and the other second; if both fail the HUD shows the error with Retry and Capture
clipboard. Long snippets are truncated to the configured limit (12k, 50k, 100k or 200k,
capped by the provider ceiling) for the prompt only; the preview keeps the full text.
Selection explain and translate are capped at 4,000 characters in both the UI and the
backend.

Markdown renders with selectable text. Selecting part of an answer opens a popup with
Explain, Translate, save to Notes, Copy and a streamed result panel. Answers can be spoken
with edge-tts (mpv, then pw-play, then espeak-ng), copied, or saved as a memory card.

## Keys

| Key | Action |
| :--- | :--- |
| `1`–`5` | Translate, Explain, TL;DR, Rephrase, Examples |
| `6` | Bind Ask to the selection and focus the question bar |
| `Enter` | Run the recommended action on the selection |
| `Ctrl+Enter` | Send the free-form question |
| `Ctrl+N` / `Ctrl+L` | Start a new chat |
| `Alt+S` | Save the current answer as a memory card |
| `Ctrl+C` | Copy the selection, otherwise the whole answer |
| `/` | Focus the question bar, or search in the memory view |
| `Esc` | Close the popup, leave profile editing, return to the assistant view, clear the question, or close the HUD |

## Views

The header switches between assistant, history, memory and profile. Memory holds an inner
challenge view for the Gauntlet.

- History lists saved conversations from `chats.json`. It supports search by title, content
  and tag, tag chips, a starred filter, rename, pin, delete, Markdown export through
  `wl-copy`, and New Chat.
- Memory lists knowledge, fact and context cards with mastery status, due count, search,
  edit, delete, per-card trap removal, enrich, and Practice, which starts a due card or the
  daily Gauntlet. Distillation turns recent history into proposals; each proposal is shown
  with its source excerpt and must be accepted or dismissed before it becomes a card.
- Profile has two tabs: AI Engine & Keys (provider, API keys, truncation limit) and
  Developer Dossier (environment, languages, style, bilingual notes, custom notes, reset and
  save), plus a read-only learner model showing weakest domains and top blindspots.

Personal context is a footer toggle. While it is off, prompts exclude the profile, learner
model, workspace and memory injection; the stored memory file is not modified.

## Gauntlet

Practice generates multi-tier questions per card, takes typed answers, and grades them with
a verdict, score, strengths and blindspots. A card is promoted to mastered only on a pass at
0.85 or above; the answer is compressed, personal traps are recorded, and the next review is
scheduled with SM-2.

## IPC

The `assistant` target exposes `trigger()`, `toggle()`, `setView(view)`,
`toggleQuickNote()`, `toggleNotes()` and `startGauntlet(cardId)`.

## Configuration

`~/.config/caelestia/assistant.json` holds `primary` (gemini or groq), `max_chars`,
`tts_voice_en`, `tts_voice_ar`, `tts_voice_fr` and `credential_backend`. Keys are resolved
in this order: `GEMINI_API_KEY` / `GROQ_API_KEY` environment variables, secret-tool, a
private `assistant_secrets.json` (mode 0600), then the legacy key fields in
`assistant.json`.

State files in `~/.config/caelestia`: `assistant_history.json`, `chats.json`,
`assistant_memory.json`, `assistant_memory_proposals.json`, `assistant_profile.json` and
`learner_profile.json`. Memory writes are debounced and written atomically with a backup.

`assistant_api.py`, `assistant_common.py` and `memory_engine.py` use only the Python
standard library. The TTS script expects edge-tts in the local venv.
