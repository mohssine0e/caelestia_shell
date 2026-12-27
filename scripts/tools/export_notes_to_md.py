#!/usr/bin/env python3
"""One-time export: copy kept captures from notes.sqlite3 to inbox/*.md.

Reads the database read-only. Never deletes data. Run with --dry-run first.
"""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import notes_files as store


def export(database: Path, dry_run: bool = False) -> dict:
    if not database.is_file():
        raise SystemExit(f'Database not found: {database}')
    db = sqlite3.connect(f'file:{database}?mode=ro', uri=True, timeout=5)
    db.row_factory = sqlite3.Row
    try:
        rows = db.execute(
            "SELECT id, created_at, title, raw_content FROM notes "
            "WHERE deleted_at IS NULL AND keep_decision != 'skip' AND category != 'noise' "
            "AND TRIM(raw_content) != '' ORDER BY created_at").fetchall()
    finally:
        db.close()
    written = skipped = 0
    if not dry_run:
        store.INBOX.mkdir(mode=0o700, parents=True, exist_ok=True)
    existing = {path.stem for path in store.INBOX.glob('*.md')}
    for row in rows:
        stamp = re.sub(r'[^0-9]', '', str(row['created_at'] or ''))[:14] or 'capture'
        capture_id = f'{stamp}-{str(row["id"])[:8]}'
        if capture_id in existing:
            skipped += 1
            continue
        title = re.sub(r'\s+', ' ', str(row['title'] or '')).strip()[:100]
        if not title:
            first = next((line.strip().lstrip('#').strip()
                          for line in str(row['raw_content']).splitlines() if line.strip()), '')
            title = first[:80] or 'Untitled capture'
        created = str(row['created_at'] or '') or store.now_iso()
        content = (f'---\nid: {capture_id}\ntitle: {title}\ncreated: {created}\n'
                   f'source: {row["id"]}\n---\n{str(row["raw_content"]).rstrip()}\n')
        if not dry_run:
            store.atomic_write(store.INBOX / f'{capture_id}.md', content)
        written += 1
        existing.add(capture_id)
    return {'total': len(rows), 'written': written, 'skipped': skipped,
            'inbox': str(store.INBOX)}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--database', default=str(store.NOTES_DIR / 'notes.sqlite3'))
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    report = export(Path(args.database), args.dry_run)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
