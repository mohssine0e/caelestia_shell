"""File-backed course operations; provider calls are replaced with fixed responses."""

import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
import markdown_lessons as lessons


class MarkdownLessonsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.root_patch = patch.object(lessons, 'ROOT', root / 'notes')
        self.state_patch = patch.object(lessons, 'STATE', root / 'state.json')
        self.local_patch = patch.object(lessons, 'LOCAL_ROOT', root / 'local')
        self.secrets_patch = patch.object(lessons.notes_backend, '_detect_sensitive_content', return_value='')
        for active in (self.root_patch, self.state_patch, self.local_patch, self.secrets_patch):
            active.start()
            self.addCleanup(active.stop)

    def provider(self, response):
        active = patch.object(lessons.notes_backend, '_run_provider',
                              return_value=(json.dumps(response), 'mock'))
        active.start()
        self.addCleanup(active.stop)

    def test_generate_review_accept_and_undo(self):
        self.provider({'title': 'Sample Topic', 'lessons': [
            {'subconcept': 'Overview', 'title': 'Overview',
             'content': 'A short introduction.\n\n## Quick recall\n\n- One useful fact.\n\n```diagram\ntitle: Flow\nInput -> Output\n```'},
            {'subconcept': 'Commands', 'title': 'Commands',
             'content': '## Quick recall\n\n- One command.\n\n```bash\necho ok\n```'},
        ]})
        created = lessons.generate_course({'topic': 'Sample Topic'})
        self.assertEqual(2, len(created['lessons']))
        course = lessons.ROOT / 'sample-topic'
        self.assertTrue((course / 'course.json').exists())
        first = created['lesson_id']
        original = lessons.response(first)
        self.assertIn('## Quick recall', original['content'])
        self.assertIn({'title': 'Quick recall', 'level': 2},
                      lessons.lessons()[0]['sections'])

        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'The overview explains the idea.', 'suggestions': []}), 'mock')):
            answer = lessons.review({'id': first, 'question': 'Explain this'})
        self.assertEqual([], answer['suggestions'])

        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Add an example and a missing lesson.', 'suggestions': [
                {'action': 'add', 'heading': 'Quick recall', 'before': '',
                 'after': '> Watch out: This is only an example.', 'reason': 'Prevent confusion.'},
                {'action': 'new_lesson', 'heading': 'Examples', 'before': '',
                 'after': '# Examples\n\n## Quick recall\n\n- A worked example.',
                 'reason': 'Course lacks worked examples.'},
            ]}), 'mock')) as provider:
            proposal = lessons.review({'id': first}, fill=True)
            context = json.loads(provider.call_args.args[1])
            self.assertIn('```bash', context['neighboring_lessons'][0]['content'])
        self.assertEqual(2, len(proposal['suggestions']))
        self.assertEqual(original['content'], lessons.response(first)['content'])
        accepted = lessons.accept({'id': first, 'request_id': proposal['request_id']}, True)
        self.assertIn('Watch out', accepted['content'])
        self.assertEqual(3, len(lessons.lessons()))
        self.assertIn('03-examples.md', (course / 'course.json').read_text())
        reverted = lessons.undo({'id': first})
        self.assertEqual(original['content'], reverted['content'])
        self.assertEqual(2, len(lessons.lessons()))
        self.assertNotIn('03-examples.md', (course / 'course.json').read_text())

    def test_stale_save_and_duplicate_topic(self):
        self.provider({'title': 'Sample', 'lessons': [
            {'subconcept': 'A', 'title': 'A', 'content': '## Quick recall\n\n- A\n\n```diagram\ntitle: Flow\nA -> B\n```'},
            {'subconcept': 'B', 'title': 'B', 'content': '## Quick recall\n\n- B\n\n```bash\necho B\n```'},
        ]})
        result = lessons.generate_course({'topic': 'Sample'})
        with self.assertRaises(ValueError):
            lessons.generate_course({'topic': 'Sample'})
        with self.assertRaises(ValueError):
            lessons.save({'id': result['lesson_id'], 'revision': 'stale', 'content': 'x'})

    def test_ask_can_propose_precise_diagram_replacement(self):
        self.provider({'title': 'Kubernetes', 'lessons': [
            {'subconcept': 'Overview', 'title': 'Overview',
             'content': '## Architecture\n\n```diagram\ntitle: Flow\nClient -> API\n```'},
            {'subconcept': 'Commands', 'title': 'Commands',
             'content': '## Inspect\n\n```bash\nkubectl get pods\n```'},
        ]})
        lesson_id = lessons.generate_course({'topic': 'Kubernetes'})['lesson_id']
        old = '```diagram\ntitle: Flow\nClient -> API\n```'
        new = '```diagram\ntitle: Flow\nClient -> API\nAPI -> etcd\n```'
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'I can make that flow clearer.',
            'suggestions': [{'action': 'replace', 'heading': 'Architecture',
                             'before': old, 'after': new, 'reason': 'Show the API state store.'}],
        }), 'mock')):
            proposed = lessons.review({'id': lesson_id, 'question': 'Clarify this diagram'})
        self.assertEqual(1, len(proposed['suggestions']))
        self.assertIn(old, lessons.response(lesson_id)['content'])
        accepted = lessons.accept({'id': lesson_id, 'suggestion_id': proposed['suggestions'][0]['id']})
        self.assertIn(new, accepted['content'])
        self.assertNotIn(old, accepted['content'])

    def test_course_without_diagram_is_allowed(self):
        self.provider({'title': 'Small topic', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': 'A concise definition.\n\n```bash\necho ok\n```'},
            {'subconcept': 'Usage', 'title': 'Usage',
             'content': 'A practical explanation.\n\n```bash\necho done\n```'},
        ]})
        created = lessons.generate_course({'topic': 'Small topic'})
        self.assertEqual(2, len(created['lessons']))
        path = Path(created['lessons'][0]['path'])
        path.write_text(path.read_text() + '\n## Added later\n\nA concise explanation.\n\n### Detail\n\n```bash\n## Not a heading\n```\n')
        sections = next(item['sections'] for item in lessons.lessons() if item['id'] == created['lesson_id'])
        self.assertEqual([{'title': 'Added later', 'level': 2},
                          {'title': 'Detail', 'level': 3}], sections)

    def test_capture_archive_stays_local_and_read_only(self):
        database = Path(self.temp.name) / 'captures.sqlite'
        db = sqlite3.connect(database)
        db.execute('CREATE TABLE notes (id TEXT, title TEXT, raw_content TEXT, deleted_at TEXT, '
                   'keep_decision TEXT, category TEXT, created_at TEXT)')
        db.execute('INSERT INTO notes VALUES (?,?,?,?,?,?,?)',
                   ('note-1', 'My note', 'A private capture', None, 'keep', 'personal', '2026-01-01'))
        db.commit()
        db.close()
        with patch.object(lessons.notes_backend, 'database_path', return_value=database):
            listed = lessons.list_response()['lessons']
        self.assertEqual('captured-inbox', listed[0]['id'])
        self.assertTrue(listed[0]['read_only'])
        archive = Path(listed[0]['path'])
        self.assertIn('A private capture', archive.read_text())
        self.assertEqual(0o600, archive.stat().st_mode & 0o777)
        with self.assertRaises(ValueError):
            lessons.review({'id': 'captured-inbox', 'question': 'Explain this'})


if __name__ == '__main__':
    unittest.main()
