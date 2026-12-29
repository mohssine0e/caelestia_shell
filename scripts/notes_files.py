#!/usr/bin/env python3
"""File-only notes store. Courses are folders of Markdown files, captures are
single Markdown files, pending AI edits are unified diff files.

JSON over stdin/stdout, one process per action.
"""

from __future__ import annotations

import difflib
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import unicodedata
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

try:
    from ai_provider import run_provider as _run_provider
except ModuleNotFoundError:
    from scripts.ai_provider import run_provider as _run_provider

NOTES_DIR = Path(os.environ.get('CAELESTIA_NOTES_DIR',
    Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local' / 'share')) / 'caelestia' / 'notes')).expanduser().resolve()
ROOT = Path(os.environ.get('CAELESTIA_LESSONS_DIR', NOTES_DIR / 'lessons')).expanduser().resolve()
INBOX = Path(os.environ.get('CAELESTIA_NOTES_INBOX', NOTES_DIR / 'inbox')).expanduser().resolve()
PENDING = Path(os.environ.get('CAELESTIA_NOTES_PENDING', NOTES_DIR / '.pending')).expanduser().resolve()
ARCHIVE = Path(os.environ.get('CAELESTIA_NOTES_ARCHIVE', NOTES_DIR / 'archive')).expanduser().resolve()
STUDY = Path(os.environ.get('CAELESTIA_NOTES_STUDY', NOTES_DIR / 'study')).expanduser().resolve()

META = re.compile(r'\A---\n(.*?)\n---\n', re.S)
SLUG = re.compile(r'[^a-z0-9]+')
MAX_FILE = 200_000


# ── helpers ────────────────────────────────────────────────────────────────

def slug(value: str) -> str:
    text = unicodedata.normalize('NFKD', str(value)).encode('ascii', 'ignore').decode('ascii')
    return SLUG.sub('-', text.casefold()).strip('-')[:60]


def digest(text: str) -> str:
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec='seconds')


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=path.name + '.', dir=path.parent)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def inside(path: Path, root: Path) -> bool:
    resolved = path.resolve()
    return resolved == root or root in resolved.parents


def metadata(text: str) -> dict[str, str]:
    match = META.match(text)
    result: dict[str, str] = {}
    if match:
        for line in match.group(1).splitlines():
            if ':' in line:
                key, value = line.split(':', 1)
                result[key.strip()] = value.strip().strip('"\'')
        if not all(result.get(key) for key in ('id', 'topic', 'subconcept')):
            return {}
    return result


def raw_meta(text: str) -> dict[str, str]:
    """Parse front matter without requiring lesson keys."""
    match = META.match(text)
    result: dict[str, str] = {}
    if match:
        for line in match.group(1).splitlines():
            if ':' in line:
                key, value = line.split(':', 1)
                result[key.strip()] = value.strip().strip('"\'')
    return result


def body_of(text: str) -> str:
    return META.sub('', text, count=1)


def first_title(text: str, fallback: str) -> str:
    match = re.search(r'^# (.+)$', body_of(text), re.M)
    return match.group(1).strip() if match else fallback


def humanize(value: str) -> str:
    words = [word for word in re.split(r'[-_\s]+', value) if word]
    return ' '.join(word[:1].upper() + word[1:] for word in words) or value


def lesson_sections(text: str) -> list[dict[str, Any]]:
    sections = []
    in_fence = False
    for line in body_of(text).splitlines():
        stripped = line.strip()
        if stripped.startswith('```'):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        match = re.match(r'^(#{2,4})\s+(.+?)\s*#*\s*$', line)
        if match:
            sections.append({'title': match.group(2).strip(), 'level': len(match.group(1))})
    return sections


def course_title(folder: Path) -> str:
    manifest = folder / 'course.json'
    if manifest.is_file():
        try:
            data = json.loads(manifest.read_text(encoding='utf-8'))
            if isinstance(data, dict) and str(data.get('title') or '').strip():
                return str(data['title']).strip()
        except (OSError, json.JSONDecodeError):
            pass
    return humanize(folder.name)


def file_order(path: Path, meta: dict[str, str]) -> int:
    raw = str(meta.get('order', ''))
    if raw.isdigit():
        return int(raw)
    match = re.match(r'^(\d+)[-_]', path.name)
    if match:
        return int(match.group(1)) * 10
    return 1000


def entry_for(path: Path, course_id: str) -> dict[str, Any]:
    text = path.read_text(encoding='utf-8')
    meta = metadata(text)
    stem = re.sub(r'^\d+[-_]', '', path.stem)
    lesson_id = meta.get('id') or f'{course_id}-{slug(stem) or "lesson"}'
    return {
        'id': lesson_id,
        'course': course_id,
        'topic': meta.get('topic') or course_title(path.parent),
        'title': first_title(text, meta.get('subconcept') or humanize(stem)),
        'subconcept': meta.get('subconcept') or first_title(text, humanize(stem)),
        'order': file_order(path, meta),
        'path': str(path),
        'file': str(path.relative_to(ROOT)),
        'related': [item.strip() for item in str(meta.get('related') or '').split(',') if item.strip()],
        'revision': digest(text),
        'sections': lesson_sections(text),
    }


def lesson_files(root: Path | None = None) -> list[Path]:
    base = root or ROOT
    if not base.is_dir():
        return []
    found = []
    for path in sorted(base.glob('*/*.md')):
        if path.name.lower() == 'readme.md' or path.is_symlink() or not path.is_file():
            continue
        if not inside(path, base):
            continue
        found.append(path)
    return found


def lessons() -> list[dict[str, Any]]:
    entries = []
    seen: set[str] = set()
    for path in lesson_files():
        entry = entry_for(path, path.parent.name)
        if entry['id'] in seen:
            raise ValueError(f'Lesson ID {entry["id"]} is used twice.')
        seen.add(entry['id'])
        entries.append(entry)
    return sorted(entries, key=lambda e: (e['course'].casefold(), e['order'], e['title'].casefold()))


def find(lesson_id: str) -> tuple[dict[str, Any], Path, str]:
    for entry in lessons():
        if entry['id'] == lesson_id:
            path = Path(entry['path'])
            if not inside(path, ROOT):
                raise ValueError('Lesson path is outside the notes folder.')
            return entry, path, path.read_text(encoding='utf-8')
    raise ValueError('Lesson not found.')


def capture_files() -> list[Path]:
    if not INBOX.is_dir():
        return []
    return sorted((p for p in INBOX.glob('*.md') if p.is_file() and not p.is_symlink()),
                  key=lambda p: p.name, reverse=True)


def capture_entry(path: Path) -> dict[str, Any]:
    text = path.read_text(encoding='utf-8')
    meta = metadata(text)
    body = body_of(text).strip()
    created = meta.get('created') or datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat(timespec='seconds')
    return {
        'id': path.stem,
        'title': meta.get('title') or first_title(text, body.splitlines()[0][:80] if body else 'Untitled capture'),
        'created': created,
        'path': str(path),
        'size': len(body),
        'snippet': re.sub(r'\s+', ' ', body)[:180],
    }


def find_capture(capture_id: str) -> Path:
    if not re.fullmatch(r'[A-Za-z0-9._-]+', capture_id):
        raise ValueError('Invalid capture id.')
    path = INBOX / f'{capture_id}.md'
    if not path.is_file() or not inside(path, INBOX):
        raise ValueError('Capture not found.')
    return path


# ── actions ────────────────────────────────────────────────────────────────

def list_response() -> dict[str, Any]:
    entries = lessons()
    courses: dict[str, dict[str, Any]] = {}
    if ROOT.is_dir():
        for folder in sorted(ROOT.iterdir()):
            if folder.is_dir() and not folder.is_symlink():
                courses[folder.name] = {'id': folder.name, 'title': course_title(folder), 'lessons': []}
    for entry in entries:
        course = courses.setdefault(entry['course'], {
            'id': entry['course'],
            'title': course_title(ROOT / entry['course']),
            'lessons': [],
        })
        course['lessons'].append(entry['id'])
    captures = [capture_entry(path) for path in capture_files()]
    pending = pending_list()
    return {
        'success': True,
        'lessons': entries,
        'courses': sorted(courses.values(), key=lambda c: c['title'].casefold()),
        'captures': captures,
        'pending': pending,
    }


def read_response(lesson_id: str) -> dict[str, Any]:
    entry, _, text = find(lesson_id)
    return {'success': True, 'lesson': entry, 'content': text, 'revision': digest(text)}


def search_lessons(payload: dict[str, Any]) -> dict[str, Any]:
    query = str(payload.get('query') or '').strip()
    if len(query) < 2:
        return {'success': True, 'query': query, 'results': [], 'total': 0}
    limit = max(1, min(int(payload.get('limit', 40)), 100))
    needle = query.casefold()
    results: list[dict[str, Any]] = []
    seen: set[tuple[str, str]] = set()

    def add(entry: dict[str, Any], section: str, text: str) -> None:
        key = (entry['id'], section)
        if key in seen or len(results) >= limit:
            return
        seen.add(key)
        results.append({'lesson_id': entry['id'], 'topic': entry['topic'],
                        'course': entry['course'], 'title': entry['title'],
                        'subconcept': entry.get('subconcept') or entry['title'],
                        'section': section, 'snippet': text[:200]})

    for entry in lessons():
        for field in ('topic', 'title'):
            if needle in str(entry[field]).casefold():
                add(entry, '', str(entry[field]))
        text = Path(entry['path']).read_text(encoding='utf-8')
        section = ''
        buffer: list[str] = []
        in_fence = False

        def flush() -> None:
            joined = '\n'.join(buffer)
            at = joined.casefold().find(needle)
            if at >= 0:
                start = max(0, at - 60)
                add(entry, section, joined[start:at + len(query) + 100])

        for line in body_of(text).splitlines():
            stripped = line.strip()
            if stripped.startswith('```'):
                in_fence = not in_fence
            elif not in_fence:
                match = re.match(r'^(#{2,4})\s+(.+?)\s*#*\s*$', line)
                if match:
                    flush()
                    buffer = []
                    section = match.group(2).strip()
                    if needle in section.casefold():
                        add(entry, section, section)
                    continue
            buffer.append(line)
        flush()

    for path in capture_files():
        text = body_of(path.read_text(encoding='utf-8')).strip()
        at = text.casefold().find(needle)
        if at >= 0 and len(results) < limit:
            results.append({'lesson_id': f'capture:{path.stem}', 'topic': 'Drafts', 'course': 'drafts',
                            'title': capture_entry(path)['title'], 'section': '',
                            'subconcept': 'Drafts',
                            'snippet': text[max(0, at - 60):at + len(query) + 100]})
    return {'success': True, 'query': query, 'results': results, 'total': len(results)}


def capture(payload: dict[str, Any]) -> dict[str, Any]:
    text = str(payload.get('text') or '').strip()
    if not text:
        raise ValueError('Write something to save.')
    if len(text) > MAX_FILE:
        raise ValueError('Capture is too large.')
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S')
    capture_id = stamp
    counter = 2
    while (INBOX / f'{capture_id}.md').exists():
        capture_id = f'{stamp}-{counter}'
        counter += 1
    first_line = next((line.strip().lstrip('#').strip() for line in text.splitlines() if line.strip()), '')
    title = re.sub(r'\s+', ' ', str(payload.get('title') or first_line)).strip()[:100] or 'Untitled capture'
    content = (f'---\nid: {capture_id}\ntitle: {title}\ncreated: {now_iso()}\n---\n{text}\n')
    path = INBOX / f'{capture_id}.md'
    atomic_write(path, content)
    return {'success': True, 'capture': capture_entry(path)}


def save(payload: dict[str, Any]) -> dict[str, Any]:
    entry, path, current = find(str(payload.get('id') or ''))
    if payload.get('revision') and payload['revision'] != digest(current):
        raise ValueError('The lesson changed since you opened it. Reload before saving.')
    content = str(payload.get('content') or '')
    if not content.strip():
        raise ValueError('The lesson is empty.')
    if len(content) > MAX_FILE:
        raise ValueError('Lesson is too large.')
    meta = metadata(content)
    if meta and meta.get('id') and meta['id'] != entry['id']:
        raise ValueError('Keep the lesson ID unchanged.')
    atomic_write(path, content if content.endswith('\n') else content + '\n')
    return read_response(entry['id'])


def _write_rewritten(entry: dict[str, Any], path: Path, current: str, old_body: str,
                     body: str, message: str = 'Lesson updated.') -> dict[str, Any]:
    body = normalize_markdown(body).strip()
    if not body:
        raise RuntimeError('The AI returned an empty lesson.')
    missing = _missing_from_lesson(old_body, body)
    if missing:
        raise RuntimeError('The AI changed or removed existing lesson content ('
                           + '; '.join(missing[:3]) + '). The lesson was not saved.')
    match = META.match(current)
    prefix = current[:match.end()] if match else ''
    new_text = prefix + body
    if not new_text.endswith('\n'):
        new_text += '\n'
    if len(new_text) > MAX_FILE:
        raise ValueError('Lesson is too large.')
    if new_text == current:
        return {'success': True, 'message': 'No changes needed.', **read_response(entry['id'])}
    atomic_write(path, new_text)
    return {'success': True, 'message': message, **read_response(entry['id'])}


def apply_rewrite(payload: dict[str, Any]) -> dict[str, Any]:
    entry, path, current = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    if payload.get('revision') and payload['revision'] != digest(current):
        raise ValueError('The lesson changed since you opened it. Reload before saving.')
    content = str(payload.get('content') or '').strip()
    if not content:
        raise ValueError('The rewrite is empty.')
    return _write_rewritten(entry, path, current, body_of(current).strip(), content)


def _progress(current: int, total: int) -> None:
    sys.stderr.write(json.dumps({'progress': {'current': current, 'total': total}}) + '\n')
    sys.stderr.flush()


def propose_rewrite(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, current = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    if payload.get('revision') and payload['revision'] != digest(current):
        raise ValueError('The lesson changed since you opened it. Reload before saving.')
    scope = str(payload.get('scope') or 'lesson').strip().lower()
    instruction = re.sub(r'\s+', ' ', str(payload.get('instruction') or '')).strip()
    if not instruction:
        raise ValueError('Describe the change first.')
    if scope not in ('lesson', 'topic'):
        raise ValueError('Unknown rewrite scope.')
    example_block = ''
    examp = _style_examples(entry['course'], entry['id'], 1, 1200)
    if examp:
        example_block = ('\n\nSTYLE EXAMPLE (match this Markdown style, do not copy its facts):\n'
                         + examp[0]['markdown'])
    topic = str(entry.get('topic') or '').casefold()
    if scope == 'topic':
        lessons_in_topic = [item for item in lessons()
                            if str(item.get('topic') or '').casefold() == topic]
        if len(lessons_in_topic) > 12:
            raise ValueError('This topic has too many lessons to rewrite at once.')
        candidates: list[tuple[dict[str, Any], str, str]] = []
        for item in lessons_in_topic:
            try:
                full = Path(item['path']).read_text(encoding='utf-8')
            except OSError:
                continue
            old_body = body_of(full).strip()
            if old_body:
                candidates.append((item, full, old_body))
        if not candidates:
            raise RuntimeError('No lessons in this topic could be rewritten.')
        files: list[dict[str, str]] = []
        for index, (item, full, old_body) in enumerate(candidates, 1):
            _progress(index, len(candidates))
            raw = (f'TARGET LESSON: {item["title"]}\n\n{old_body[:9000]}'
                   f'{example_block}\n\nINSTRUCTION:\n{instruction[:2000]}')
            body = _preserving_answer(REWRITE_INSTRUCTION_PROMPT, raw, old_body)
            files.append({'id': item['id'], 'title': item['title'],
                          'content': body, 'previous': full})
        selected = next((f for f in files if f['id'] == entry['id']), files[0])
        return {'success': True, 'scope': 'topic', 'lesson_id': entry['id'],
                'content': selected['content'], 'files': files}
    old_body = body_of(current).strip()
    raw = (f'TARGET LESSON: {entry["title"]}\n\n{old_body[:9000]}'
           f'{example_block}\n\nINSTRUCTION:\n{instruction[:2000]}')
    body = _preserving_answer(REWRITE_INSTRUCTION_PROMPT, raw, old_body)
    return {'success': True, 'scope': 'lesson', 'lesson_id': entry['id'],
            'content': body, 'previous': current}


def apply_rewrite_many(payload: dict[str, Any]) -> dict[str, Any]:
    files = payload.get('files')
    if not isinstance(files, list) or not files:
        raise ValueError('No rewrites to apply.')
    updated = 0
    for item in files:
        if not isinstance(item, dict):
            continue
        entry, path, current = find(str(item.get('id') or ''))
        content = str(item.get('content') or '').strip()
        if not content:
            continue
        old_body = body_of(current).strip()
        body = normalize_markdown(content).strip()
        missing = _missing_from_lesson(old_body, body)
        if missing:
            raise RuntimeError('The AI changed or removed existing lesson content ('
                               + '; '.join(missing[:3]) + '). The lesson was not saved.')
        match = META.match(current)
        prefix = current[:match.end()] if match else ''
        new_text = prefix + body
        if not new_text.endswith('\n'):
            new_text += '\n'
        if len(new_text) > MAX_FILE:
            raise ValueError('Lesson is too large.')
        if new_text != current:
            atomic_write(path, new_text)
            updated += 1
    current_id = str(payload.get('id') or '').strip()
    result = read_response(current_id) if current_id else {'success': True}
    result['message'] = f'Rewrote {updated} lesson(s).' if updated else 'No changes needed.'
    return result


def restore_rewrites(payload: dict[str, Any]) -> dict[str, Any]:
    files = payload.get('files')
    if not isinstance(files, list) or not files:
        raise ValueError('No changes to undo.')
    restored = 0
    for item in files:
        if not isinstance(item, dict):
            continue
        _entry, path, _current = find(str(item.get('id') or ''))
        content = str(item.get('content') or '')
        if not content:
            continue
        if len(content) > MAX_FILE:
            raise ValueError('Lesson is too large.')
        atomic_write(path, content if content.endswith('\n') else content + '\n')
        restored += 1
    current_id = str(payload.get('id') or '').strip()
    result = read_response(current_id) if current_id else {'success': True}
    result['message'] = 'Change undone.' if restored else 'No changes to undo.'
    return result


def create_course(payload: dict[str, Any]) -> dict[str, Any]:
    title = re.sub(r'\s+', ' ', str(payload.get('title') or '')).strip()
    if not title:
        raise ValueError('Enter a course name.')
    course_id = slug(title)
    if not course_id:
        raise ValueError('Enter a course name with letters or numbers.')
    folder = ROOT / course_id
    if folder.exists():
        raise ValueError('That course already exists.')
    folder.mkdir(mode=0o700, parents=True)
    atomic_write(folder / 'course.json', json.dumps({'id': course_id, 'title': title}, ensure_ascii=False, indent=2) + '\n')
    return {'success': True, 'course': {'id': course_id, 'title': title, 'lessons': []}}


def delete_lesson(payload: dict[str, Any]) -> dict[str, Any]:
    lesson_id = str(payload.get('id') or '').strip()
    entry, path, _ = find(lesson_id)
    if not inside(path, ROOT) or path.is_symlink():
        raise ValueError('Lesson path is unavailable.')
    trash = ARCHIVE / 'trash'
    trash.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = trash / f'{datetime.now().strftime("%Y%m%d-%H%M%S")}-{path.parent.name}-{path.name}'
    shutil.move(str(path), str(target))
    return {'success': True, 'deleted': lesson_id, 'moved_to': str(target)}


def resolve_course(value: str) -> str:
    value = str(value or '').strip()
    if ROOT.is_dir():
        for folder in sorted(ROOT.iterdir()):
            if not folder.is_dir() or folder.is_symlink():
                continue
            if folder.name == value or course_title(folder).casefold() == value.casefold():
                return folder.name
        for entry in lessons():
            if entry['topic'].casefold() == value.casefold():
                return entry['course']
    return value


def delete_course(payload: dict[str, Any]) -> dict[str, Any]:
    course_id = resolve_course(str(payload.get('course') or payload.get('topic') or ''))
    if not re.fullmatch(r'[A-Za-z0-9._-]+', course_id):
        raise ValueError('Invalid course id.')
    folder = ROOT / course_id
    if not folder.is_dir() or not inside(folder, ROOT):
        raise ValueError('Course not found.')
    trash = ARCHIVE / 'trash'
    trash.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = trash / f'{datetime.now().strftime("%Y%m%d-%H%M%S")}-course-{course_id}'
    shutil.move(str(folder), str(target))
    return {'success': True, 'deleted': course_id, 'moved_to': str(target)}


# ── pending patches ────────────────────────────────────────────────────────

def pending_paths() -> list[Path]:
    if not PENDING.is_dir():
        return []
    return sorted(p for p in PENDING.glob('*.patch') if p.is_file() and not p.is_symlink())


def parse_patch(text: str) -> tuple[dict[str, str], str]:
    """Split '# key: value' header lines from the unified diff."""
    meta: dict[str, str] = {}
    lines = text.splitlines()
    index = 0
    while index < len(lines) and lines[index].startswith('#'):
        key, _, value = lines[index][1:].partition(':')
        meta[key.strip()] = value.strip()
        index += 1
    return meta, '\n'.join(lines[index:]) + ('\n' if index < len(lines) else '')


def _added_text(diff: str) -> str:
    lines = [line[1:] for line in diff.splitlines()
             if line.startswith('+') and not line.startswith('+++')]
    return '\n'.join(lines).strip('\n')


def _pending_preview(meta: dict[str, str], diff: str, kind: str) -> str:
    added = _added_text(diff)
    if kind == 'summary':
        return re.sub(r'^\s*>\s*\*\*Summary:\*\*\s*', '', added).strip()
    if kind == 'link':
        return ''
    if kind == 'append':
        return added.strip()
    if kind not in ('tidy', 'merge', 'new'):
        return added.strip()
    target_rel = meta.get('target', '')
    if meta.get('action') == 'new_file':
        text = '\n'.join(line[1:] for line in diff.splitlines()
                         if line.startswith('+') and not line.startswith('+++'))
    else:
        if target_rel.startswith('inbox/'):
            target = INBOX / target_rel.split('/', 1)[1]
        else:
            target = ROOT / target_rel
        try:
            if target.is_file() and inside(target, INBOX if target_rel.startswith('inbox/') else ROOT):
                text = apply_unified(target.read_text(encoding='utf-8'), diff, target_rel)
            else:
                text = added
        except (ValueError, OSError):
            text = added
    return body_of(text).strip()


def pending_entry(path: Path) -> dict[str, Any]:
    text = path.read_text(encoding='utf-8')
    meta, diff = parse_patch(text)
    target = meta.get('target', '')
    action = meta.get('action', 'edit')
    kind = meta.get('kind', '')
    if not kind:
        if action == 'new_file':
            kind = 'new'
        elif target.startswith('inbox/'):
            kind = 'tidy'
        else:
            kind = 'edit'
    return {
        'id': path.stem,
        'target': target,
        'action': action,
        'kind': kind,
        'lesson': meta.get('lesson', ''),
        'title': meta.get('title', ''),
        'course': meta.get('course', ''),
        'capture': meta.get('capture', ''),
        'reason': meta.get('reason', ''),
        'preview': _pending_preview(meta, diff, kind),
        'diff': diff.strip('\n'),
    }


def pending_list(include_diff: bool = True) -> list[dict[str, Any]]:
    entries = []
    for path in pending_paths():
        entry = pending_entry(path)
        if not include_diff:
            entry.pop('diff', None)
        entries.append(entry)
    return entries


def find_patch(patch_id: str) -> Path:
    if not re.fullmatch(r'[A-Za-z0-9._-]+', patch_id):
        raise ValueError('Invalid patch id.')
    path = PENDING / f'{patch_id}.patch'
    if not path.is_file() or not inside(path, PENDING):
        raise ValueError('Pending edit not found.')
    return path


def apply_unified(base: str, diff: str, target_name: str) -> str:
    """Apply one unified diff to text. Raise on any mismatch."""
    lines = diff.splitlines()
    try:
        start = next(i for i, line in enumerate(lines) if line.startswith('@@'))
    except StopIteration:
        raise ValueError('The patch has no changes.')
    old = base.splitlines()
    result: list[str] = []
    cursor = 0
    index = start
    while index < len(lines):
        match = re.match(r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@', lines[index])
        if not match:
            raise ValueError('Bad patch header.')
        old_start = int(match.group(1))
        old_count = int(match.group(2) or 1)
        new_count = int(match.group(4) or 1)
        if old_start == 0 and old_count == 0:
            pos = 0
        else:
            pos = old_start - 1
        if pos < cursor:
            raise ValueError('Overlapping patch hunks.')
        result.extend(old[cursor:pos])
        cursor = pos
        index += 1
        seen_old = seen_new = 0
        while index < len(lines):
            line = lines[index]
            if line.startswith('@@') or line.startswith('--- ') or line.startswith('+++ '):
                break
            if line.startswith(' '):
                if cursor >= len(old) or old[cursor] != line[1:]:
                    raise ValueError('The file changed since the edit was made. Dismiss this edit.')
                result.append(old[cursor])
                cursor += 1
                seen_old += 1
                seen_new += 1
            elif line.startswith('-'):
                if cursor >= len(old) or old[cursor] != line[1:]:
                    raise ValueError('The file changed since the edit was made. Dismiss this edit.')
                cursor += 1
                seen_old += 1
            elif line.startswith('+'):
                result.append(line[1:])
                seen_new += 1
            elif line.startswith('\\'):
                pass
            else:
                break
            index += 1
        if seen_old != old_count or seen_new != new_count:
            raise ValueError('The patch does not match the file. Dismiss this edit.')
    result.extend(old[cursor:])
    return '\n'.join(result) + '\n'


def accept(payload: dict[str, Any]) -> dict[str, Any]:
    path = find_patch(str(payload.get('patch_id') or payload.get('id') or ''))
    text = path.read_text(encoding='utf-8')
    meta, diff = parse_patch(text)
    action = meta.get('action', 'edit')

    # Re-read from disk at accept time, so a stale patch is rejected, not applied.
    text = path.read_text(encoding='utf-8')
    if action == 'new_file':
        rel = meta.get('target', '')
        if not rel or rel.startswith('/') or '..' in Path(rel).parts:
            raise ValueError('Bad target path in the patch.')
        target = ROOT / rel
        if not inside(target, ROOT):
            raise ValueError('Bad target path in the patch.')
        content = ''.join(line[1:] + '\n' for line in diff.splitlines() if line.startswith('+') and not line.startswith('+++'))
        if target.exists():
            raise ValueError('That file already exists. Dismiss this edit.')
        atomic_write(target, content)
        patch_id = path.stem
        path.unlink(missing_ok=True)
        _archive_capture_if_done(meta.get('capture', ''), patch_id)
        return {'success': True, 'accepted': patch_id, 'file': rel}

    rel = meta.get('target', '')
    if not rel or rel.startswith('/') or '..' in Path(rel).parts:
        raise ValueError('Bad target path in the patch.')
    inbox_target = rel.startswith('inbox/')
    if inbox_target:
        name = rel.split('/', 1)[1]
        if not re.fullmatch(r'[A-Za-z0-9._-]+\.md', name):
            raise ValueError('Bad target path in the patch.')
        target = INBOX / name
        root = INBOX
    else:
        target = ROOT / rel
        root = ROOT
    if not target.is_file() or not inside(target, root):
        raise ValueError('Target file not found. Dismiss this edit.')
    base = target.read_text(encoding='utf-8')
    updated = apply_unified(base, diff, rel)
    atomic_write(target, updated)
    patch_id = path.stem
    path.unlink(missing_ok=True)
    if inbox_target:
        for extra in [item.strip() for item in meta.get('merge', '').split(',') if item.strip()]:
            _archive_capture(extra)
        return {'success': True, 'accepted': patch_id, 'file': rel, 'revision': digest(updated)}
    backup = ARCHIVE / 'backups' / f'{datetime.now().strftime("%Y%m%d-%H%M%S")}-{target.parent.name}-{target.name}'
    if not backup.exists():
        atomic_write(backup, base)
    _archive_capture_if_done(meta.get('capture', ''), patch_id)
    entry = entry_for(target, target.parent.name)
    return {'success': True, 'accepted': patch_id, 'lesson': entry, 'revision': digest(updated)}


def _archive_capture(capture_id: str) -> None:
    if not capture_id:
        return
    source = INBOX / f'{capture_id}.md'
    if not source.is_file() or not inside(source, INBOX):
        return
    folder = ARCHIVE / 'captures'
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = folder / source.name
    counter = 2
    while target.exists():
        target = folder / f'{source.stem}-{counter}.md'
        counter += 1
    shutil.move(str(source), str(target))


def _archive_capture_if_done(capture_id: str, patch_id: str) -> None:
    """Move the inbox capture to the archive when no pending edit needs it."""
    if not capture_id or capture_id == patch_id:
        return
    for other in pending_paths():
        other_meta, _ = parse_patch(other.read_text(encoding='utf-8'))
        if other_meta.get('capture') == capture_id:
            return
    _archive_capture(capture_id)


def dismiss(payload: dict[str, Any]) -> dict[str, Any]:
    path = find_patch(str(payload.get('patch_id') or payload.get('id') or ''))
    path.unlink(missing_ok=True)
    return {'success': True, 'dismissed': path.stem}


LESSON_STYLE = """
Markdown style rules for all lesson text and notes you write:
- Put one blank line after every heading.
- Put one blank line before and after every list, blockquote, and fenced block.
- Start each `##` section with one short paragraph that explains the idea, then use bullets or subsections for key points.
- Start key bullets with a bold term: `- **Term**: short explanation.`
- Use `###` for subtopics. Do not nest lists deeper than one level.
- Do not repeat the lesson title as a heading.
- Use fenced blocks with a language for commands and code. Keep commands, flags, paths, and code exact.
- Use a fenced ```diagram block for flows, and a fenced ```toolcard block with JSON for a short list of useful commands, when they help.
- Use `> **Watch out:** ...` for traps and common mistakes.
- Keep every fact from the source. Style is not filler. Do not invent facts.
- Write only the parts the source covers. If the source is part 1, write only part 1.
"""

HEADING_RE = re.compile(r'^(#{1,6})\s+\S')
LIST_RE = re.compile(r'^\s*(?:[-*+]|\d+[.)])\s+')
FENCE_RE = re.compile(r'^\s*```')
QUOTE_RE = re.compile(r'^\s*>')


def normalize_markdown(text: str) -> str:
    """Normalize blank lines around blocks. Keep fenced block content exact."""
    text = str(text or '').replace('\r\n', '\n').replace('\r', '\n')
    prefix = ''
    match = META.match(text)
    if match:
        prefix = text[:match.end()]
        text = text[match.end():]
    lines = text.split('\n')
    out: list[str] = []
    in_fence = False

    def blank() -> None:
        if out and out[-1] != '':
            out.append('')

    def next_nonblank(start: int) -> str:
        for j in range(start, len(lines)):
            if lines[j].strip():
                return lines[j]
        return ''

    for i, raw_line in enumerate(lines):
        if in_fence:
            out.append(raw_line)
            if FENCE_RE.match(raw_line):
                in_fence = False
                if next_nonblank(i + 1):
                    blank()
            continue
        line = raw_line.rstrip()
        if not line:
            blank()
            continue
        if FENCE_RE.match(line):
            blank()
            out.append(line)
            in_fence = True
            continue
        if HEADING_RE.match(line):
            blank()
            out.append(line)
            following = next_nonblank(i + 1)
            if following and not (HEADING_RE.match(following) or QUOTE_RE.match(following) or FENCE_RE.match(following)):
                blank()
            continue
        if QUOTE_RE.match(line):
            if out and not QUOTE_RE.match(out[-1]):
                blank()
            out.append(line)
            following = next_nonblank(i + 1)
            if following and not QUOTE_RE.match(following):
                blank()
            continue
        if LIST_RE.match(line):
            if out and out[-1] != '' and not LIST_RE.match(out[-1]) and not re.match(r'^\s+\S', out[-1]):
                blank()
            out.append(line)
            following = next_nonblank(i + 1)
            if following and not LIST_RE.match(following) and not re.match(r'^\s+\S', following) and not FENCE_RE.match(following):
                blank()
            continue
        out.append(line)
    while out and out[-1] == '':
        out.pop()
    body = '\n'.join(out)
    return prefix + body + ('\n' if body else '')


def _headings_only(text: str) -> list[str]:
    result: list[str] = []
    in_fence = False
    for line in str(text or '').splitlines():
        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        match = re.match(r'^(#{1,6})\s+(.+?)\s*#*\s*$', line)
        if match:
            result.append(match.group(2).strip())
    return result


def _fenced_blocks(text: str) -> list[tuple[str, str]]:
    blocks: list[tuple[str, str]] = []
    in_fence = False
    lang = ''
    buf: list[str] = []
    for line in str(text or '').splitlines():
        if FENCE_RE.match(line):
            if in_fence:
                blocks.append((lang.casefold(), '\n'.join(buf).strip()))
                in_fence = False
                lang = ''
                buf = []
            else:
                in_fence = True
                lang = line.strip()[3:].strip()
            continue
        if in_fence:
            buf.append(line)
    return blocks


def _missing_from_lesson(old_body: str, new_body: str) -> list[str]:
    """Return old headings and fenced blocks that are absent from the new body."""
    missing: list[str] = []
    new_headings = {item.casefold() for item in _headings_only(new_body)}
    for heading in _headings_only(old_body):
        if heading.casefold() not in new_headings:
            missing.append(f'heading "{heading}"')
    new_blocks = _fenced_blocks(new_body)
    for lang, content in _fenced_blocks(old_body):
        if content and (lang, content) not in new_blocks:
            missing.append(f'```{lang} block')
    return missing


def _empty_sections(text: str) -> list[str]:
    """Return level-2+ headings that have no content before the next heading."""
    empty: list[str] = []
    current: str | None = None
    has_content = False
    in_fence = False
    for line in str(text or '').splitlines():
        if FENCE_RE.match(line):
            if in_fence:
                in_fence = False
            else:
                has_content = True
                in_fence = True
            continue
        if in_fence:
            continue
        if line.lstrip().startswith('#'):
            match = re.match(r'^(#{1,6})\s+(.+?)\s*#*\s*$', line)
            if match:
                if current and not has_content:
                    empty.append(current)
                current = match.group(2).strip() if len(match.group(1)) >= 2 else None
                has_content = False
                continue
        if line.strip():
            has_content = True
    if current and not has_content:
        empty.append(current)
    return empty


def _trim_example(body: str, max_chars: int) -> str:
    if len(body) <= max_chars:
        return body
    cut = body[:max_chars]
    newline = cut.rfind('\n')
    if newline > 0:
        cut = cut[:newline]
    fences = [match.start() for match in re.finditer(r'(?m)^```', cut)]
    if len(fences) % 2:
        cut = cut[:fences[-1]].rstrip()
    return cut


def _style_examples(course_id: str = '', exclude_id: str = '', limit: int = 2,
                    max_chars: int = 1500) -> list[dict[str, str]]:
    """Pick short, well-structured lesson bodies as Markdown style examples."""
    candidates: list[tuple[int, str, str, str]] = []
    for item in lessons():
        if exclude_id and item['id'] == exclude_id:
            continue
        try:
            body = body_of(Path(item['path']).read_text(encoding='utf-8')).strip()
        except OSError:
            continue
        if not body:
            continue
        score = 0
        if '```' in body:
            score += 3
        for marker in ('```diagram', '```toolcard', '> **'):
            if marker in body:
                score += 2
        if re.search(r'^## ', body, re.M):
            score += 2
        if re.search(r'^- \*\*', body, re.M):
            score += 1
        if course_id and item['course'] == course_id:
            score += 4
        candidates.append((score, item['id'], item['title'], _trim_example(body, max_chars)))
    candidates.sort(key=lambda item: (-item[0], item[1]))
    return [{'title': title, 'markdown': body}
            for _score, _id, title, body in candidates[:limit]]


def _preserving_answer(prompt: str, raw: str, old_body: str) -> str:
    """Run the AI, normalize its Markdown, and keep old headings and blocks."""
    def ask(text: str) -> str:
        answer, _provider = _run_provider(text, raw)
        return normalize_markdown(META.sub('', answer.strip(), count=1).strip())

    body = ask(prompt)
    missing = _missing_from_lesson(old_body, body)
    if missing:
        retry = (prompt + '\n\nCORRECTION: Your previous answer removed existing content. '
                 'Return the full lesson Markdown again. Keep every existing heading and every '
                 'fenced block exactly. Missing: ' + '; '.join(missing[:8]))
        body = ask(retry)
        missing = _missing_from_lesson(old_body, body)
        if missing:
            raise RuntimeError('The AI changed or removed existing lesson content ('
                               + '; '.join(missing[:3]) + '). The lesson was not saved.')
    if not body:
        raise RuntimeError('The AI returned an empty lesson.')
    return body


REWRITE_PROMPT = """
You rewrite one Markdown lesson for a private notes app.
Return only the complete rewritten lesson body in Markdown. No front matter, no commentary, no JSON.
Keep every existing heading and every fenced code, diagram, or toolcard block exactly.
Keep every fact. You may improve structure, wording, and formatting.
""" + LESSON_STYLE

ORGANIZE_PROMPT = """
You organize a private developer notes inbox. You get one new capture, the
current course and lesson list, and style_examples. Decide where the capture belongs.
Return one strict JSON object and no other text:
{
  "edits": [
    {"action": "append", "lesson_id": "existing-id", "heading": "Short heading",
     "markdown": "Markdown to add", "reason": "Short reason"},
    {"action": "new_lesson", "course_id": "existing-course-id", "title": "Lesson title",
     "markdown": "Lesson body without the title heading", "reason": "Short reason"},
    {"action": "new_course", "course": "Course name", "title": "Lesson title",
     "markdown": "Lesson body", "reason": "Short reason"}
  ]
}

Rules:
- Use append when an existing lesson already covers the topic. Do not repeat
  facts that are already in the lesson. Use a short heading, or an existing
  heading when the new text fits under it.
- Use new_lesson when the capture is a new topic for an existing course.
- Use new_course only when no existing course fits.
- Preserve every command, code block, error message, path, flag and
  identifier exactly. Put commands and code in fenced blocks with a language.
- Keep the language of the capture (English, French, Arabic, Darija...).
- Do not invent facts. Do not add filler.
- If the capture is noise, spam or has no useful content, return {"edits": []}.
- Follow the Markdown style in style_examples when you write lesson or note Markdown.
- Return at most 3 edits.
""" + LESSON_STYLE


def _parse_edits(answer: str) -> list[dict[str, Any]]:
    text = answer.strip()
    fence = re.match(r'^```(?:json)?\s*\n(.*?)\n```$', text, re.S)
    if fence:
        text = fence.group(1)
    start, end = text.find('{'), text.rfind('}')
    if start < 0 or end < start:
        raise RuntimeError('The AI answer was not valid JSON.')
    parsed = _loads_json(text[start:end + 1])
    if isinstance(parsed, dict):
        edits = parsed.get('edits', [])
    elif isinstance(parsed, list):
        edits = parsed
    else:
        edits = []
    return [edit for edit in edits if isinstance(edit, dict)][:3]


def _write_patch(patch_id: str, meta: dict[str, str], diff: str) -> str:
    key = re.sub(r'[^a-z0-9-]+', '-', patch_id.casefold()).strip('-') or 'edit'
    candidate = key
    counter = 2
    while (PENDING / f'{candidate}.patch').exists():
        candidate = f'{key}-{counter}'
        counter += 1
    header = ''.join(f'# {name}: {value}\n' for name, value in meta.items() if value)
    atomic_write(PENDING / f'{candidate}.patch', header + diff)
    return candidate


def _edit_patch(patch_id: str, target_rel: str, old: str, new: str,
                meta: dict[str, str]) -> str:
    diff = ''.join(difflib.unified_diff(
        old.splitlines(keepends=True), new.splitlines(keepends=True),
        fromfile=f'a/{target_rel}', tofile=f'b/{target_rel}'))
    if not diff:
        raise ValueError('The edit changes nothing.')
    return _write_patch(patch_id, {'target': target_rel, 'action': 'edit', **meta}, diff)


def _new_file_patch(patch_id: str, target_rel: str, content: str, meta: dict[str, str]) -> str:
    lines = content.splitlines()
    diff = ['--- /dev/null', f'+++ b/{target_rel}', f'@@ -0,0 +1,{len(lines)} @@']
    diff += ['+' + line for line in lines]
    return _write_patch(patch_id, {'target': target_rel, 'action': 'new_file', **meta}, '\n'.join(diff) + '\n')


def _lesson_text(course_id: str, course_name: str, lesson_title: str, markdown: str) -> tuple[str, str]:
    """Build the file name and full text for a new lesson."""
    folder = ROOT / course_id
    numbers = [int(m.group(1)) for p in folder.glob('*.md')
               if (m := re.match(r'^(\d+)[-_]', p.name))]
    index = max(numbers, default=0) + 1
    name_slug = slug(lesson_title) or 'lesson'
    filename = f'{index:02d}-{name_slug}.md'
    lesson_id = f'{course_id}-{name_slug}'
    body = normalize_markdown(markdown).strip()
    if not re.match(r'^#\s+\S', body):
        body = f'# {lesson_title}\n\n{body}'
    text = (f'---\nid: {lesson_id}\ntopic: {course_name}\nsubconcept: {lesson_title}\n'
            f'order: {index * 10}\n---\n{body}\n')
    return f'{course_id}/{filename}', text


def _course_slug_for(name: str) -> tuple[str, str]:
    name = re.sub(r'\s+', ' ', name).strip()
    candidate = slug(name)
    if not candidate:
        raise ValueError('Course name has no letters.')
    if not (ROOT / candidate).is_dir():
        return candidate, name
    for title in (name, humanize(candidate)):
        if course_title(ROOT / candidate).casefold() == title.casefold():
            return candidate, course_title(ROOT / candidate)
    return candidate, name


def organize(payload: dict[str, Any]) -> dict[str, Any]:
    capture_id = str(payload.get('capture_id') or payload.get('id') or '').strip()
    if not capture_id:
        raise ValueError('Choose a capture to organize.')
    path = find_capture(capture_id)
    text = body_of(path.read_text(encoding='utf-8')).strip()
    if not text:
        raise ValueError('This capture is empty.')
    entries = lessons()
    courses: dict[str, dict[str, Any]] = {}
    for entry in entries:
        course = courses.setdefault(entry['course'], {
            'id': entry['course'],
            'title': course_title(ROOT / entry['course']),
            'lessons': [],
        })
        course['lessons'].append({'id': entry['id'], 'title': entry['title']})
    request = {
        'capture': {'id': capture_id, 'title': capture_entry(path)['title'], 'text': text[:6000]},
        'courses': list(courses.values()),
        'style_examples': _style_examples(limit=2, max_chars=1500),
    }
    answer, _provider = _run_provider(
        ORGANIZE_PROMPT, json.dumps(request, ensure_ascii=False, indent=2))
    edits = _parse_edits(answer)
    created: list[str] = []
    for edit in edits:
        action = str(edit.get('action') or 'append')
        reason = re.sub(r'\s+', ' ', str(edit.get('reason') or '')).strip()[:160]
        markdown = normalize_markdown(str(edit.get('markdown') or ''))
        if not markdown.strip() and action != 'append':
            continue
        base_meta = {'capture': capture_id, 'reason': reason}
        if action == 'append':
            lesson_id = str(edit.get('lesson_id') or '').strip()
            entry = next((item for item in entries if item['id'] == lesson_id), None)
            if entry is None:
                continue
            old = Path(entry['path']).read_text(encoding='utf-8')
            heading = re.sub(r'\s+', ' ', str(edit.get('heading') or '')).strip()
            block = markdown
            if heading and heading.casefold() != entry['title'].casefold():
                block = f'## {heading}\n\n{markdown}'
            block = normalize_markdown(block)
            if not block.strip():
                continue
            empty = _empty_sections(block)
            if empty:
                raise ValueError(f'The AI returned an empty section: {empty[0]}')
            new = old.rstrip() + '\n\n' + block + '\n'
            if new == old:
                continue
            patch_id = _edit_patch(f'append-{lesson_id}', entry['file'], old, new,
                                   {**base_meta, 'kind': 'append', 'lesson': lesson_id,
                                    'title': entry['title']})
            created.append(patch_id)
        elif action == 'new_lesson':
            course_id = str(edit.get('course_id') or '').strip()
            if not re.fullmatch(r'[A-Za-z0-9._-]+', course_id) or not (ROOT / course_id).is_dir():
                continue
            title = re.sub(r'\s+', ' ', str(edit.get('title') or '')).strip()[:80]
            if not title:
                continue
            empty = _empty_sections(markdown)
            if empty:
                raise ValueError(f'The AI returned an empty section: {empty[0]}')
            rel, content = _lesson_text(course_id, course_title(ROOT / course_id), title, markdown)
            patch_id = _new_file_patch(f'new-{course_id}-{title}', rel, content,
                                       {**base_meta, 'kind': 'new', 'title': title, 'course': course_id})
            created.append(patch_id)
        elif action == 'new_course':
            course_name = re.sub(r'\s+', ' ', str(edit.get('course') or '')).strip()[:60]
            title = re.sub(r'\s+', ' ', str(edit.get('title') or course_name)).strip()[:80]
            if not course_name or not title:
                continue
            empty = _empty_sections(markdown)
            if empty:
                raise ValueError(f'The AI returned an empty section: {empty[0]}')
            course_id, display = _course_slug_for(course_name)
            rel, content = _lesson_text(course_id, display, title, markdown)
            patch_id = _new_file_patch(f'new-{course_id}-{title}', rel, content,
                                       {**base_meta, 'kind': 'new', 'title': title, 'course': course_id})
            created.append(patch_id)
    message = (f'{len(created)} suggestion(s) ready in Drafts and the lessons.' if created
               else 'The AI found nothing useful to change.')
    return {'success': True, 'capture_id': capture_id, 'created': created,
            'message': message, 'pending': pending_list(include_diff=False)}


# ── AI helpers ──────────────────────────────────────────────────────────────

INVALID_JSON_ESCAPE = re.compile(r'\\(?!["\\\\/bfnrt]|u[0-9a-fA-F]{4})')


def _loads_json(text: str) -> Any:
    """Parse AI JSON, repairing invalid backslash escapes such as a lone \\u."""
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        fixed = INVALID_JSON_ESCAPE.sub(r'\\\\', text)
        try:
            return json.loads(fixed)
        except json.JSONDecodeError:
            return json.loads(fixed, strict=False)


def _json_answer(answer: str) -> Any:
    text = answer.strip()
    fence = re.match(r'^```(?:json)?\s*\n(.*?)\n```$', text, re.S)
    if fence:
        text = fence.group(1)
    starts = [index for index in (text.find('{'), text.find('[')) if index >= 0]
    if not starts:
        raise RuntimeError('The AI answer was not valid JSON.')
    start = min(starts)
    end = text.rfind('}' if text[start] == '{' else ']')
    if end < start:
        raise RuntimeError('The AI answer was not valid JSON.')
    return _loads_json(text[start:end + 1])


def _capture_text(capture_id: str, title: str, created: str, body: str) -> str:
    title = re.sub(r'\s+', ' ', title).strip()[:100] or 'Untitled capture'
    return f'---\nid: {capture_id}\ntitle: {title}\ncreated: {created}\n---\n{body.strip()}\n'


def _clean_sentence(answer: str) -> str:
    text = re.sub(r'\s+', ' ', answer).strip()
    text = re.sub(r'^>\s*', '', text).strip('"\'').strip()
    return text[:400]


TIDY_PROMPT = """
You tidy a private developer note capture. Rewrite it as clean Markdown.
Return one strict JSON object and no other text:
{"title": "Short title", "markdown": "Cleaned Markdown body"}

Rules:
- Keep every command, code block, error message, path, flag and identifier exactly.
- Put commands and code in fenced blocks with a language.
- Use short headings and bullet lists where it helps.
- Keep the language of the capture (English, French, Arabic, Darija...).
- Do not invent facts. Do not add filler. Do not add a top title heading.
- If the capture is already clean, return it almost unchanged.
- Return at most 2000 words.
""" + LESSON_STYLE


def tidy_capture(payload: dict[str, Any]) -> dict[str, Any]:
    capture_id = str(payload.get('capture_id') or payload.get('id') or '').strip()
    path = find_capture(capture_id)
    current = path.read_text(encoding='utf-8')
    raw = raw_meta(current)
    body = body_of(current).strip()
    if not body:
        raise ValueError('This capture is empty.')
    answer, _provider = _run_provider(TIDY_PROMPT, body[:8000])
    parsed = _json_answer(answer)
    if not isinstance(parsed, dict):
        raise RuntimeError('The AI answer had an unexpected shape.')
    markdown = normalize_markdown(str(parsed.get('markdown') or ''))
    if not markdown.strip():
        raise RuntimeError('The AI returned no text for this capture.')
    title = re.sub(r'\s+', ' ', str(parsed.get('title') or raw.get('title') or capture_entry(path)['title'])).strip()[:100]
    created = raw.get('created') or now_iso()
    updated = _capture_text(capture_id, title, created, markdown)
    if updated.strip() == current.strip():
        return {'success': True, 'capture_id': capture_id, 'created': [],
                'message': 'The capture is already clean. No edit needed.'}
    patch_id = _edit_patch(f'tidy-{capture_id}', f'inbox/{capture_id}.md', current, updated,
                           {'kind': 'tidy', 'capture': capture_id, 'title': title, 'reason': 'Tidy note'})
    return {'success': True, 'capture_id': capture_id, 'created': [patch_id],
            'message': 'AI tidy suggestion is ready in Drafts.'}


LINKS_PROMPT = """
You suggest related notes for a private learning notes app.
You get one lesson and a list of other lessons (id, topic, title).
Pick up to 4 lessons that are truly related to the lesson.
Return one strict JSON object and no other text:
{"links": [{"id": "lesson-id", "reason": "Short reason"}]}

Rules:
- Use only the given ids. No self link. No duplicates.
- Return {"links": []} when no lesson relates well.
- Keep each reason short (max 12 words). Use the lesson language.
"""


def suggest_links(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    related = set(entry['related'])
    candidates = [item for item in lessons()
                  if item['id'] != entry['id'] and item['id'] not in related]
    if not candidates:
        return {'success': True, 'suggestions': [], 'message': 'No other lessons to link.'}
    request = {
        'lesson': {'id': entry['id'], 'topic': entry['topic'], 'title': entry['title'],
                   'text': body_of(text).strip()[:5000]},
        'candidates': [{'id': item['id'], 'topic': item['topic'], 'title': item['title']}
                       for item in candidates],
    }
    answer, _provider = _run_provider(LINKS_PROMPT, json.dumps(request, ensure_ascii=False, indent=2))
    parsed = _json_answer(answer)
    links = parsed.get('links', []) if isinstance(parsed, dict) else parsed if isinstance(parsed, list) else []
    by_id = {item['id']: item for item in candidates}
    suggestions: list[dict[str, Any]] = []
    seen: set[str] = set()
    for link in links:
        if not isinstance(link, dict):
            continue
        link_id = str(link.get('id') or '').strip()
        if link_id not in by_id or link_id in seen:
            continue
        seen.add(link_id)
        target = by_id[link_id]
        suggestions.append({
            'id': link_id, 'topic': target['topic'], 'title': target['title'],
            'subconcept': target['subconcept'],
            'reason': re.sub(r'\s+', ' ', str(link.get('reason') or '')).strip()[:120],
        })
        if len(suggestions) >= 4:
            break
    message = '' if suggestions else 'The AI found no related lessons.'
    return {'success': True, 'suggestions': suggestions, 'message': message}


def _with_related(text: str, ids: list[str]) -> str:
    match = META.match(text)
    if not match:
        raise ValueError('This lesson has no front matter to update.')
    matter = match.group(1)
    line = 'related: ' + ', '.join(ids)
    if re.search(r'^related:.*$', matter, re.M):
        matter = re.sub(r'^related:.*$', lambda _m: line, matter, count=1, flags=re.M)
    else:
        matter = matter.rstrip('\n') + '\n' + line
    return '---\n' + matter + '\n---\n' + text[match.end():]


def add_link(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    target_id = str(payload.get('target_id') or payload.get('related_id') or '').strip()
    target = next((item for item in lessons() if item['id'] == target_id), None)
    if target is None or target_id == entry['id']:
        raise ValueError('Choose a related lesson first.')
    if target_id in entry['related']:
        return {'success': True, 'created': [], 'message': 'That lesson is already linked.'}
    updated = _with_related(text, entry['related'] + [target_id])
    patch_id = _edit_patch(f'link-{entry["id"]}-{target_id}', entry['file'], text, updated,
                           {'kind': 'link', 'lesson': entry['id'], 'title': entry['title'],
                            'reason': f'Add related link: {target["subconcept"]}'})
    return {'success': True, 'created': [patch_id],
            'message': 'Link suggestion is ready below. Press Accept to add it.'}


CARDS_PROMPT = """
You make study cards for one lesson in a private notes app.
Return one strict JSON object and no other text:
{"cards": [{"q": "Question", "a": "Short answer"}]}

Rules:
- Make 3 to 5 cards that cover the key points of the lesson.
- Each question must be answerable from the lesson text alone.
- Keep answers short (max 40 words). Do not invent facts.
- Use the same language as the lesson.
"""


def _quiz_stats(saved: Any) -> dict[str, dict[str, int]]:
    raw = saved.get('quiz') if isinstance(saved, dict) else None
    stats: dict[str, dict[str, int]] = {}
    if isinstance(raw, dict):
        for question, value in raw.items():
            if not isinstance(value, dict):
                continue
            try:
                right = max(0, int(value.get('right', 0)))
                wrong = max(0, int(value.get('wrong', 0)))
            except (TypeError, ValueError):
                continue
            if right or wrong:
                stats[str(question)] = {'right': right, 'wrong': wrong}
    return stats


def study_cards(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    cache = STUDY / f'{slug(entry["id"]) or "lesson"}.json'
    saved: dict[str, Any] = {}
    if cache.is_file():
        try:
            loaded = json.loads(cache.read_text(encoding='utf-8'))
            if isinstance(loaded, dict):
                saved = loaded
        except (OSError, json.JSONDecodeError):
            saved = {}
    if saved and not payload.get('refresh'):
        cards = saved.get('cards', [])
        if cards:
            return {'success': True, 'cards': cards, 'cached': True, 'title': entry['title'],
                    'stats': _quiz_stats(saved)}
    body = body_of(text).strip()
    if not body:
        raise ValueError('This lesson has no text for cards.')
    answer, _provider = _run_provider(CARDS_PROMPT, f'{entry["title"]}\n\n{body[:8000]}')
    parsed = _json_answer(answer)
    raw_cards = parsed.get('cards', []) if isinstance(parsed, dict) else parsed if isinstance(parsed, list) else []
    cards = []
    for card in raw_cards:
        if not isinstance(card, dict):
            continue
        question = re.sub(r'\s+', ' ', str(card.get('q') or card.get('question') or '')).strip()
        answer_text = str(card.get('a') or card.get('answer') or '').strip()
        if question and answer_text:
            cards.append({'q': question[:200], 'a': answer_text[:600]})
        if len(cards) >= 5:
            break
    if not cards:
        raise RuntimeError('The AI returned no study cards.')
    kept = {card['q'] for card in cards}
    stats = {question: value for question, value in _quiz_stats(saved).items() if question in kept}
    record: dict[str, Any] = {'lesson_id': entry['id'], 'title': entry['title'],
                              'created': now_iso(), 'cards': cards}
    if stats:
        record['quiz'] = stats
    atomic_write(cache, json.dumps(record, ensure_ascii=False, indent=2) + '\n')
    return {'success': True, 'cards': cards, 'cached': False, 'title': entry['title'],
            'stats': stats}


def quiz(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, _text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    result = study_cards({'id': entry['id']})
    return {'success': True, 'lesson_id': entry['id'], 'title': entry['title'],
            'cards': result.get('cards') or [], 'stats': result.get('stats') or {},
            'cached': bool(result.get('cached'))}


def more_quiz(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    cache = STUDY / f'{slug(entry["id"]) or "lesson"}.json'
    saved: dict[str, Any] = {}
    if cache.is_file():
        try:
            loaded = json.loads(cache.read_text(encoding='utf-8'))
            if isinstance(loaded, dict):
                saved = loaded
        except (OSError, json.JSONDecodeError):
            saved = {}
    existing_cards = [card for card in (saved.get('cards') or []) if isinstance(card, dict)]
    existing_questions = {str(card.get('q') or '').strip() for card in existing_cards}
    body = body_of(text).strip()
    if not body:
        raise ValueError('This lesson has no text for cards.')
    prompt = (CARDS_PROMPT + '\nDo not repeat any question from the existing list. '
              'Make 3 to 5 new cards that cover other parts of the lesson.')
    raw_input = f'{entry["title"]}\n\n{body[:8000]}\n\nExisting questions:\n' + '\n'.join(sorted(existing_questions))
    answer, _provider = _run_provider(prompt, raw_input)
    parsed = _json_answer(answer)
    raw_cards = parsed.get('cards', []) if isinstance(parsed, dict) else parsed if isinstance(parsed, list) else []
    new_cards = []
    for card in raw_cards:
        if not isinstance(card, dict):
            continue
        question = re.sub(r'\s+', ' ', str(card.get('q') or card.get('question') or '')).strip()
        answer_text = str(card.get('a') or card.get('answer') or '').strip()
        if question and answer_text and question not in existing_questions:
            new_cards.append({'q': question[:200], 'a': answer_text[:600]})
            existing_questions.add(question)
        if len(new_cards) >= 5:
            break
    if not new_cards:
        return {'success': True, 'cards': existing_cards, 'added': 0,
                'message': 'No new quiz cards found.'}
    all_cards = existing_cards + new_cards
    stats = _quiz_stats(saved)
    record: dict[str, Any] = {'lesson_id': entry['id'], 'title': entry['title'],
                              'created': now_iso(), 'cards': all_cards}
    if stats:
        record['quiz'] = stats
    atomic_write(cache, json.dumps(record, ensure_ascii=False, indent=2) + '\n')
    return {'success': True, 'cards': all_cards, 'added': len(new_cards),
            'stats': stats, 'message': f'Added {len(new_cards)} quiz card(s).'}


def quiz_result(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, _text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    results = payload.get('results')
    if not isinstance(results, list) or not results:
        raise ValueError('No quiz answers to save.')
    cache = STUDY / f'{slug(entry["id"]) or "lesson"}.json'
    try:
        saved = json.loads(cache.read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError):
        raise ValueError('Make the study cards first.')
    if not isinstance(saved, dict):
        raise ValueError('Make the study cards first.')
    questions = {str(card.get('q')) for card in saved.get('cards', []) if isinstance(card, dict)}
    stats = _quiz_stats(saved)
    right = wrong = 0
    for item in results:
        if not isinstance(item, dict):
            continue
        question = str(item.get('q') or '')
        if question not in questions:
            continue
        current = stats.get(question, {'right': 0, 'wrong': 0})
        if item.get('correct'):
            current['right'] += 1
            right += 1
        else:
            current['wrong'] += 1
            wrong += 1
        stats[question] = current
    if right + wrong == 0:
        raise ValueError('No quiz answers matched the study cards.')
    saved['quiz'] = stats
    atomic_write(cache, json.dumps(saved, ensure_ascii=False, indent=2) + '\n')
    return {'success': True, 'right': right, 'wrong': wrong, 'total': right + wrong,
            'stats': stats, 'message': f'Quiz score saved: {right} of {right + wrong} right.'}


REWRITE_INSTRUCTION_PROMPT = """
You edit one Markdown lesson for a private notes app, following the user's INSTRUCTION.
Return only the complete edited lesson body in Markdown. No front matter, no commentary, no JSON.
You get one TARGET LESSON, the user's INSTRUCTION, and optional STYLE EXAMPLE.
Rules:
- Follow the instruction exactly. Change only what the instruction asks to change. Never edit other lessons.
- Keep every existing heading and every fenced code, diagram, or toolcard block exactly.
- Do not invent facts. If the instruction asks for a rewrite (more readable, better structure), keep the same facts and the same sections.
- If the instruction asks to add content, add only correct facts in the same language.
- Use the language of the lesson, unless the instruction asks for another language.
""" + LESSON_STYLE

ASK_LESSON_PROMPT = """
You answer a question about one topic in a private notes app.
You get several lessons from that topic. Use only the lesson text below.
You only answer questions. Never rewrite, restyle, shorten, translate, or edit a lesson. Never return a full lesson.
If the user asks you to change or add to a lesson, do not do it. Say briefly to use the Rewrite button, and answer only any question part.
Return one strict JSON object and no other text:
{"answer": "Direct answer in Markdown"}
Rules:
- answer: direct, concise answer in Markdown.
- If the lessons do not cover the question, say so clearly in answer and do not guess.
- Use the language of the question.
"""


def ask_lesson(payload: dict[str, Any]) -> dict[str, Any]:
    entry, _path, text = find(str(payload.get('id') or payload.get('lesson_id') or ''))
    question = re.sub(r'\s+', ' ', str(payload.get('question') or '')).strip()
    if not question:
        raise ValueError('Write a question first.')
    topic = str(entry.get('topic') or '').casefold()
    sources: list[str] = []
    used = 0
    lessons_in_topic = [item for item in lessons() if str(item.get('topic') or '').casefold() == topic]
    for item in lessons_in_topic:
        try:
            body = body_of(Path(item['path']).read_text(encoding='utf-8')).strip()
        except OSError:
            continue
        if not body:
            continue
        chunk = f'LESSON: {item["title"]}\n\n{body}'
        remaining = 12000 - used
        if remaining <= 0:
            break
        if len(chunk) > remaining:
            chunk = chunk[:remaining]
        sources.append(chunk)
        used += len(chunk)
    if not sources:
        sources = [f'LESSON: {entry["title"]}\n\n{body_of(text).strip()[:12000]}']
    raw = (f'TOPIC: {entry.get("topic") or entry["title"]}\n\n' + '\n\n---\n\n'.join(sources)
           + f'\n\nQUESTION: {question[:1000]}')
    answer, _provider = _run_provider(ASK_LESSON_PROMPT, raw)
    data = _json_answer(answer)
    if isinstance(data, dict) and data.get('answer'):
        answer_text = str(data.get('answer') or '').strip()
    else:
        answer_text = answer.strip()
    if not answer_text:
        raise RuntimeError('The AI returned an empty answer.')
    return {'success': True, 'answer': answer_text, 'lesson_id': entry['id'],
            'topic': entry.get('topic') or ''}


DUPLICATES_PROMPT = """
You review the drafts of a private learning notes app.
You get a list of captures (id, title, text). Find groups of captures that
cover the same topic and could be merged into one note.
Return one strict JSON object and no other text:
{"groups": [{"capture_ids": ["id1", "id2"], "title": "Merged note title",
  "reason": "Short reason"}]}

Rules:
- Use only the given ids. Each capture goes in at most one group.
- Only group captures that truly cover the same topic. Do not group unrelated notes.
- Each group needs at least 2 captures.
- Return {"groups": []} when nothing should be merged.
- Keep each reason short (max 12 words). Use the capture language.
"""


def find_duplicates(_payload: dict[str, Any]) -> dict[str, Any]:
    paths = capture_files()[:40]
    if len(paths) < 2:
        return {'success': True, 'groups': [], 'message': 'Add more captures to find duplicates.'}
    items = []
    for path in paths:
        body = body_of(path.read_text(encoding='utf-8')).strip()
        items.append({'id': path.stem, 'title': capture_entry(path)['title'], 'text': body[:800]})
    answer, _provider = _run_provider(DUPLICATES_PROMPT, json.dumps({'captures': items}, ensure_ascii=False, indent=2))
    parsed = _json_answer(answer)
    raw_groups = parsed.get('groups', []) if isinstance(parsed, dict) else parsed if isinstance(parsed, list) else []
    valid = {item['id'] for item in items}
    groups: list[dict[str, Any]] = []
    used: set[str] = set()
    for group in raw_groups:
        if not isinstance(group, dict):
            continue
        ids = []
        for capture_id in group.get('capture_ids') or group.get('ids') or []:
            capture_id = str(capture_id).strip()
            if capture_id in valid and capture_id not in used and capture_id not in ids:
                ids.append(capture_id)
        if len(ids) < 2:
            continue
        used.update(ids)
        title = re.sub(r'\s+', ' ', str(group.get('title') or '')).strip()[:100]
        reason = re.sub(r'\s+', ' ', str(group.get('reason') or '')).strip()[:160]
        groups.append({'capture_ids': ids, 'title': title, 'reason': reason})
        if len(groups) >= 5:
            break
    message = '' if groups else 'No duplicate captures found.'
    return {'success': True, 'groups': groups, 'message': message}


MERGE_PROMPT = """
You merge several captures from a private notes inbox into one clean note.
Return one strict JSON object and no other text:
{"title": "Short title", "markdown": "Merged Markdown body"}

Rules:
- Merge all given captures. Remove repeated content, keep every unique fact.
- Keep every command, code block, error message, path, flag and identifier exactly.
- Put commands and code in fenced blocks with a language.
- Do not invent facts. Do not add a top title heading.
- Use the main language of the captures.
""" + LESSON_STYLE


def merge_captures(payload: dict[str, Any]) -> dict[str, Any]:
    raw_ids = payload.get('capture_ids') or payload.get('ids') or []
    if not isinstance(raw_ids, list):
        raise ValueError('Choose captures to merge.')
    ids: list[str] = []
    for capture_id in raw_ids:
        capture_id = str(capture_id).strip()
        if capture_id and capture_id not in ids:
            ids.append(capture_id)
    if len(ids) < 2:
        raise ValueError('Choose at least two captures to merge.')
    items = []
    for capture_id in ids:
        path = find_capture(capture_id)
        body = body_of(path.read_text(encoding='utf-8')).strip()
        items.append({'id': capture_id, 'title': capture_entry(path)['title'], 'text': body[:6000]})
    answer, _provider = _run_provider(MERGE_PROMPT, json.dumps({'captures': items}, ensure_ascii=False, indent=2))
    parsed = _json_answer(answer)
    if not isinstance(parsed, dict):
        raise RuntimeError('The AI answer had an unexpected shape.')
    markdown = normalize_markdown(str(parsed.get('markdown') or ''))
    if not markdown.strip():
        raise RuntimeError('The AI returned no merged text.')
    first = find_capture(ids[0])
    current = first.read_text(encoding='utf-8')
    raw = raw_meta(current)
    title = re.sub(r'\s+', ' ', str(parsed.get('title') or raw.get('title') or capture_entry(first)['title'])).strip()[:100]
    created = raw.get('created') or now_iso()
    updated = _capture_text(ids[0], title, created, markdown)
    if updated.strip() == current.strip() and len(ids) == 2:
        return {'success': True, 'created': [], 'message': 'The captures are already the same. No edit needed.'}
    patch_id = _edit_patch(f'merge-{ids[0]}', f'inbox/{ids[0]}.md', current, updated,
                           {'kind': 'merge', 'capture': ids[0], 'merge': ','.join(ids[1:]),
                            'title': title, 'reason': f'Merge {len(ids)} notes'})
    return {'success': True, 'created': [patch_id],
            'message': f'Merge suggestion for {len(ids)} notes is ready in Drafts.'}


# ── entry point ────────────────────────────────────────────────────────────

ACTIONS = {
    'list': lambda p: list_response(),
    'read': lambda p: read_response(str(p.get('id') or p.get('lesson_id') or '')),
    'search': search_lessons,
    'capture': capture,
    'save': save,
    'create-course': create_course,
    'delete-lesson': delete_lesson,
    'delete-course': delete_course,
    'delete-topic': lambda p: delete_course({'course': p.get('topic') or p.get('course')}),
    'pending': lambda p: {'success': True, 'pending': pending_list()},
    'accept': accept,
    'dismiss': dismiss,
    'organize': organize,
    'tidy': tidy_capture,
    'suggest-links': suggest_links,
    'add-link': add_link,
    'propose-rewrite': propose_rewrite,
    'apply-rewrite': apply_rewrite,
    'apply-rewrite-many': apply_rewrite_many,
    'restore-rewrites': restore_rewrites,
    'cards': study_cards,
    'quiz': quiz,
    'quiz-more': more_quiz,
    'quiz-result': quiz_result,
    'ask-lesson': ask_lesson,
    'duplicates': find_duplicates,
    'merge': merge_captures,
}


def main() -> int:
    payload: dict[str, Any] = {}
    try:
        action = sys.argv[1] if len(sys.argv) > 1 else ''
        if action not in ACTIONS:
            raise ValueError(f'Unknown action: {action}')
        parsed = json.loads(sys.stdin.read() or '{}')
        if isinstance(parsed, dict):
            payload = parsed
        result = ACTIONS[action](payload)
    except (KeyError, ValueError, RuntimeError, TypeError, OSError, json.JSONDecodeError) as exc:
        result = {'success': False, 'error': str(exc)}
    if payload.get('request_id'):
        result.setdefault('request_id', str(payload['request_id']))
    print(json.dumps(result, ensure_ascii=False))
    return 0 if result.get('success') else 1


if __name__ == '__main__':
    raise SystemExit(main())
