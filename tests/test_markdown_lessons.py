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
        self.backup_patch = patch.object(lessons, 'BACKUP_ROOT', root / 'backups')
        self.secrets_patch = patch.object(lessons.notes_backend, '_detect_sensitive_content', return_value='')
        for active in (self.root_patch, self.state_patch, self.local_patch, self.backup_patch, self.secrets_patch):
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
        backups = list(lessons.BACKUP_ROOT.rglob('*.md'))
        self.assertEqual(1, len(backups))
        self.assertEqual(original['content'], backups[0].read_text(encoding='utf-8'))
        self.assertEqual(3, len(lessons.lessons()))
        self.assertIn('03-examples.md', (course / 'course.json').read_text())
        reverted = lessons.undo({'id': first})
        self.assertEqual(original['content'], reverted['content'])
        self.assertEqual(2, len(lessons.lessons()))
        self.assertNotIn('03-examples.md', (course / 'course.json').read_text())

    def test_create_manual_lesson_and_course(self):
        self.provider({'mode': 'new_course', 'course': 'General', 'lesson_title': 'First note',
                       'lesson_id': '', 'related_lesson_ids': [],
                       'content': '## First note\n\nSome **text**.\n\n```text\necho hi\n```'})
        created = lessons.create_lesson({
            'content': '## First note\n\nSome **text**.\n\n```text\necho hi\n```',
        })
        self.assertEqual('General', created['topic'])
        self.assertEqual('First note', created['title'])
        self.assertEqual('created', created['action'])
        entry = next(e for e in lessons.lessons() if e['id'] == created['lesson_id'])
        text = Path(entry['path']).read_text(encoding='utf-8')
        self.assertIn('id: general-first-note', text)
        self.assertIn('# First note', text)
        self.assertIn('echo hi', text)
        manifest = json.loads((lessons.ROOT / 'general' / 'course.json').read_text(encoding='utf-8'))
        self.assertEqual(['01-first-note.md'], manifest['lessons'])

        self.provider({'mode': 'new_course', 'course': 'Docker', 'lesson_title': 'Docker run',
                       'lesson_id': '', 'related_lesson_ids': [],
                       'content': 'Docker run: docker ps shows containers.'})
        second = lessons.create_lesson({'content': 'Docker run: docker ps shows containers.'})
        self.assertEqual('Docker', second['topic'])
        self.assertTrue(second['title'].startswith('Docker run'))

        self.provider({'mode': 'new_lesson', 'course': 'General', 'lesson_title': 'First note',
                       'lesson_id': '', 'related_lesson_ids': [],
                       'content': 'Another text.'})
        duplicate = lessons.create_lesson({'content': '## First note\n\nAnother text.'})
        self.assertNotEqual(created['lesson_id'], duplicate['lesson_id'])
        self.assertEqual('general-first-note-2', duplicate['lesson_id'])
        manifest = json.loads((lessons.ROOT / 'general' / 'course.json').read_text(encoding='utf-8'))
        self.assertEqual(['01-first-note.md', '02-first-note-2.md'], manifest['lessons'])

        with self.assertRaises(ValueError):
            lessons.create_lesson({'content': '   '})

    def test_stale_save_and_duplicate_topic(self):
        self.provider({'title': 'Sample', 'lessons': [
            {'subconcept': 'A', 'title': 'A', 'content': '## Quick recall\n\n- A\n\n```diagram\ntitle: Flow\nA -> B\n```'},
            {'subconcept': 'B', 'title': 'B', 'content': '## Quick recall\n\n- B\n\n```bash\necho B\n```'},
        ]})
        result = lessons.generate_course({'topic': 'Sample'})
        duplicate = lessons.generate_course({'topic': 'Sample'})
        self.assertEqual('exists', duplicate['action'])
        self.assertEqual('Sample', duplicate['topic'])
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

    def _create_docker_course(self):
        self.provider({'title': 'Docker', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Containers\n\nDocker runs containers.\n\n```bash\ndocker ps\n```'},
            {'subconcept': 'Networking', 'title': 'Networking',
             'content': '## Compose networks\n\nCompose creates networks for services.\n\n```yaml\nservices:\n  web: {}\n```'},
        ]})
        return lessons.generate_course({'topic': 'Docker'})

    def test_smart_request_answers_long_question_without_creating_topic(self):
        created = self._create_docker_course()
        before = len(lessons.lessons())
        long_question = ('how does docker compose networking connect containers and volumes across services? '
                         + 'please explain ' * 12)
        self.assertGreater(len(long_question), 120)
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Compose creates one network per project.', 'suggestions': [],
        }), 'mock')):
            result = lessons.smart_request({'request_id': 'req-answer', 'text': long_question})
        self.assertEqual('answered', result['status'])
        self.assertEqual('req-answer', result['request_id'])
        self.assertEqual('Docker', result['topic'])
        self.assertIn('Compose', result['answer'])
        self.assertEqual(before, len(lessons.lessons()))
        self.assertEqual(created['lesson_id'], lessons.find_topic('Docker')[0]['id'])

    def test_smart_request_routes_variant_topic_to_existing(self):
        self._create_docker_course()
        before = len({item['topic'] for item in lessons.lessons()})
        result = lessons.smart_request({'request_id': 'req-variant', 'text': 'docker compose'})
        self.assertEqual('existing_topic', result['status'])
        self.assertEqual('Docker', result['topic'])
        self.assertEqual(before, len({item['topic'] for item in lessons.lessons()}))

        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added a compose volumes note.',
            'suggestions': [{'action': 'add', 'heading': '', 'before': '',
                             'after': '- Use `docker volume ls` to inspect volumes.',
                             'reason': 'Covers volume inspection.'}],
        }), 'mock')):
            proposed = lessons.smart_request({'request_id': 'req-add', 'text': 'add notes about volumes to Docker'})
        self.assertEqual('proposed', proposed['status'])
        self.assertEqual('Docker', proposed['topic'])
        self.assertEqual(1, len(proposed['suggestions']))
        self.assertIn('docker volume ls', proposed['suggestions'][0]['after'])
        target = proposed['target_lesson_id']
        original = lessons.response(target)['content']
        accepted = lessons.accept({'id': target, 'request_id': 'req-add'}, True)
        self.assertIn('docker volume ls', accepted['content'])
        reverted = lessons.undo({'id': target})
        self.assertEqual(original, reverted['content'])

    def test_smart_request_dedupes_and_preserves_unrelated_suggestions(self):
        self._create_docker_course()
        suggestion = {'action': 'add', 'heading': '', 'before': '',
                      'after': '- Always pin image tags.',
                      'reason': 'Reproducible deploys.'}
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added pinning note.', 'suggestions': [suggestion],
        }), 'mock')):
            first = lessons.smart_request({'request_id': 'req-1', 'text': 'add notes about pinning images to Docker'})
        self.assertEqual(1, len(first['suggestions']))
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added pinning note.', 'suggestions': [suggestion],
        }), 'mock')):
            second = lessons.smart_request({'request_id': 'req-2', 'text': 'add notes about pinning images to Docker'})
        state = lessons.read_state()
        lesson_suggestions = [s for s in state['suggestions'] if s['state'] == 'suggested']
        self.assertEqual(1, len(lesson_suggestions))
        self.assertEqual(1, len(second['suggestions']))

        other = {'action': 'add', 'heading': '', 'before': '',
                 'after': '- Use multi-stage builds.',
                 'reason': 'Smaller images.'}
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added build note.', 'suggestions': [other],
        }), 'mock')):
            lessons.smart_request({'request_id': 'req-3', 'text': 'add notes about build stages to Docker'})
        state = lessons.read_state()
        active = [s for s in state['suggestions'] if s['state'] == 'suggested']
        self.assertEqual(2, len(active))

    def test_smart_request_ambiguous_and_new_topic(self):
        for title, label in (('Docker', 'Docker'), ('Kubernetes', 'Kubernetes')):
            self.provider({'title': title, 'lessons': [
                {'subconcept': 'Networking', 'title': 'Networking',
                 'content': f'## Networking\n\n{label} networking basics.\n\n```bash\necho {label}\n```'},
                {'subconcept': 'Basics', 'title': 'Basics',
                 'content': f'## Basics\n\n{label} basics.\n\n```bash\necho ok\n```'},
            ]})
            lessons.generate_course({'topic': title})
        topics_before = {item['topic'] for item in lessons.lessons()}
        ambiguous = lessons.smart_request({'request_id': 'req-amb', 'text': 'networking'})
        self.assertEqual('ambiguous', ambiguous['status'])
        verify_candidates = any(item['topic'] == 'Docker' for item in ambiguous['candidates'])
        self.assertTrue(verify_candidates)
        self.assertGreaterEqual(len(ambiguous['candidates']), 2)
        self.assertEqual(topics_before, {item['topic'] for item in lessons.lessons()})

        self.provider({'title': 'Redis', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Basics\n\nRedis stores data in memory.\n\n```bash\nredis-cli ping\n```'},
            {'subconcept': 'Persistence', 'title': 'Persistence',
             'content': '## Persistence\n\nRedis can persist to disk.\n\n```bash\nredis-cli save\n```'},
        ]})
        created = lessons.smart_request({'request_id': 'req-new', 'text': 'Redis'})
        self.assertEqual('created', created['status'])
        self.assertEqual('req-new', created['request_id'])
        self.assertIn('Redis', {item['topic'] for item in lessons.lessons()})

    def test_read_only_topic_returns_clean_status(self):
        database = Path(self.temp.name) / 'captures.sqlite'
        db = sqlite3.connect(database)
        db.execute('CREATE TABLE notes (id TEXT, title TEXT, raw_content TEXT, deleted_at TEXT, '
                   'keep_decision TEXT, category TEXT, created_at TEXT)')
        db.execute('INSERT INTO notes VALUES (?,?,?,?,?,?,?)',
                   ('note-1', 'My note', 'A private capture', None, 'keep', 'personal', '2026-01-01'))
        db.commit()
        db.close()
        with patch.object(lessons.notes_backend, 'database_path', return_value=database):
            lessons.sync_captures()
        result = lessons.smart_request({'request_id': 'req-ro', 'text': 'Captures'})
        self.assertEqual('read_only', result['status'])
        self.assertEqual('Captures', result['topic'])
        generated = lessons.generate_course({'topic': 'Captures'})
        self.assertEqual('read_only', generated['action'])
        suggested = lessons.suggest_additions({'topic': 'Captures'})
        self.assertEqual('read_only', suggested['status'])

    def test_stage_answer_and_accept_all_without_request_filter(self):
        self._create_docker_course()
        target = lessons.find_topic('Docker')[0]['id']
        staged = lessons.stage_answer({'id': target, 'answer': '- Pin base image tags.'})
        self.assertEqual(1, len(staged['suggestions']))
        duplicate = lessons.stage_answer({'id': target, 'answer': '- Pin base image tags.'})
        self.assertEqual(1, len(duplicate['suggestions']))
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added another note.',
            'suggestions': [{'action': 'add', 'heading': '', 'before': '',
                             'after': '- Keep images small.', 'reason': 'Size matters.'}],
        }), 'mock')):
            review = lessons.review({'id': target, 'question': 'add another note'}, fill=True)
        self.assertEqual(2, len(review['suggestions']))
        accepted = lessons.accept({'id': target}, True)
        self.assertIn('Pin base image tags.', accepted['content'])
        self.assertIn('Keep images small.', accepted['content'])
        lessons.undo({'id': target})

    def test_fill_scope_topic_changes_default_question(self):
        self._create_docker_course()
        target = lessons.find_topic('Docker')[0]['id']
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Gaps found.', 'suggestions': [],
        }), 'mock')) as provider:
            lessons.review({'id': target, 'scope': 'topic'}, fill=True)
        context = json.loads(provider.call_args.args[1])
        self.assertIn('across this topic', context['question'])
        self.assertEqual('topic', context['scope'])

    def test_normalize_title_and_body(self):
        self.assertEqual('Overview', lessons.strip_topic_prefix('Kubernetes', 'Kubernetes — Overview'))
        self.assertEqual('JVM & runtime', lessons.strip_topic_prefix('Java Backend', 'Java backend — JVM & runtime'))
        self.assertEqual('Processes & services', lessons.strip_topic_prefix('Linux Systems', 'Linux — Processes & services'))
        self.assertEqual('Runners', lessons.strip_topic_prefix('GitHub Actions', 'Runners'))
        body = lessons.normalize_lesson_body(
            '4xx Client Errors',
            '# 4xx Client Errors\n\n## 4xx Client Errors\n\nBody paragraph.\n',
        )
        self.assertEqual('# 4xx Client Errors\n\nBody paragraph.', body)
        self.provider({'title': 'Docker', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Docker — Basics Overview',
             'content': '## Docker — Basics Overview\n\nIntro.\n\n```bash\necho ok\n```'},
            {'subconcept': 'Usage', 'title': 'Usage',
             'content': 'Useful commands.\n\n```bash\necho done\n```'},
        ]})
        created = lessons.generate_course({'topic': 'Docker'})
        course = lessons.ROOT / 'docker'
        first = (course / '01-basics-overview.md').read_text()
        self.assertIn('subconcept: Basics Overview', first)
        self.assertIn('\n---\n# Basics Overview\n\nIntro.', first)
        self.assertNotIn('## Basics Overview', first)
        self.assertEqual('Basics Overview', created['lessons'][0]['subconcept'])

    def test_manifest_order_and_accept_new_lesson(self):
        self._create_docker_course()
        target = lessons.find_topic('Docker')[0]['id']
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'answer': 'Added a troubleshooting subconcept.',
            'suggestions': [{'action': 'new_lesson', 'heading': 'Troubleshooting', 'before': '',
                             'after': '# Troubleshooting\n\n## Logs\n\n- Run `docker logs <name>`.',
                             'reason': 'Missing debug lesson.'}],
        }), 'mock')):
            proposed = lessons.review({'id': target}, fill=True)
        lessons.accept({'id': target, 'request_id': proposed['request_id']}, True)
        course = lessons.ROOT / 'docker'
        manifest = json.loads((course / 'course.json').read_text())
        new_name = manifest['lessons'][-1]
        self.assertEqual('03-troubleshooting.md', new_name)
        new_text = (course / new_name).read_text()
        self.assertIn('order: 30', new_text)
        self.assertIn('id: docker-troubleshooting', new_text)


    def test_pasted_note_proposes_new_course_before_saving(self):
        self.provider({'title': 'Linux Essential Commands', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Basics\n\nLinux commands.\n\n```bash\nls\n```'},
            {'subconcept': 'Text', 'title': 'Text',
             'content': '## Text\n\ngrep basics.\n\n```bash\ngrep x\n```'},
        ]})
        linux = lessons.generate_course({'topic': 'Linux Essential Commands'})
        pasted = ('1. Qu’est-ce qu’un système embarqué ?C’est un ordinateur intégré (ABS, fumée), '
                  'avec Linux et C sur Raspberry Pi Zero W.   \nPolycopié complet.pdf\n+ 1')
        cleaned = ('## Qu’est-ce qu’un système embarqué ?\n\nUn ordinateur intégré avec des limites '
                   'de mémoire, d’énergie et de temps.\n\n## Pourquoi Raspberry Pi Zero W ?\n\n'
                   'Linux et C sur 1 cœur pour observer priorités et retards.')
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'mode': 'new_course', 'course': 'Systèmes embarqués',
            'lesson_title': 'Introduction aux systèmes embarqués',
            'lesson_id': '', 'related_lesson_ids': [linux['lesson_id']],
            'content': cleaned,
        }), 'mock')) as provider:
            proposal = lessons.propose_note({'content': pasted})['proposal']
        self.assertTrue(provider.call_args.kwargs.get('fast'))
        payload = json.loads(provider.call_args.args[1])
        self.assertIn('Linux Essential Commands', json.dumps(payload['courses']))
        self.assertEqual('new_course', proposal['mode'])
        self.assertEqual('Systèmes embarqués', proposal['course'])
        self.assertEqual([linux['lesson_id']], proposal['related_lesson_ids'])
        self.assertIn('Polycopié', pasted)
        self.assertNotIn('Polycopié', proposal['content'])
        # Nothing was written before approval.
        self.assertEqual(2, len(lessons.lessons()))
        self.assertEqual(['Linux Essential Commands'], list({e['topic'] for e in lessons.lessons()}))

        applied = lessons.apply_note({
            'mode': proposal['mode'], 'course': proposal['course'],
            'lesson_title': proposal['lesson_title'], 'lesson_id': proposal['lesson_id'],
            'related_lesson_ids': proposal['related_lesson_ids'], 'content': proposal['content'],
        })
        self.assertEqual('created', applied['action'])
        self.assertEqual('Systèmes embarqués', applied['topic'])
        self.assertIn('systemes-embarques', applied['lesson_id'])
        saved = lessons.response(applied['lesson_id'])['content']
        self.assertIn('# Introduction aux systèmes embarqués', saved)
        self.assertIn(linux['lesson_id'], saved)
        self.assertNotIn('Polycopié', saved)

        # A follow-up paste for the same course is proposed as a new lesson there.
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'mode': 'new_lesson', 'course': 'Systèmes embarqués',
            'lesson_title': 'Ordonnancement temps réel',
            'lesson_id': '', 'related_lesson_ids': [],
            'content': 'GPOS vs RTOS : délais bornés.',
        }), 'mock')):
            second = lessons.propose_note({'content': 'GPOS vs RTOS'})['proposal']
        self.assertEqual('new_lesson', second['mode'])
        self.assertEqual('Systèmes embarqués', second['course'])
        saved_second = lessons.apply_note({
            'mode': second['mode'], 'course': second['course'],
            'lesson_title': second['lesson_title'], 'lesson_id': '',
            'related_lesson_ids': [], 'content': second['content'],
        })
        self.assertEqual('Systèmes embarqués', saved_second['topic'])
        self.assertEqual(2, len(lessons.find_topic('Systèmes embarqués')))

    def test_filing_falls_back_to_local_cleanup_when_provider_fails(self):
        self.provider({'title': 'Linux Essential Commands', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Basics\n\nLinux commands.\n\n```bash\nls\n```'},
            {'subconcept': 'Text', 'title': 'Text',
             'content': '## Text\n\ngrep basics.\n\n```bash\ngrep x\n```'},
        ]})
        lessons.generate_course({'topic': 'Linux Essential Commands'})
        pasted = ('1. Qu’est-ce qu’un système embarqué ?C’est un ordinateur intégré avec Linux et C.   \n'
                  'Polycopié complet.pdf\n+ 1\n\n2. Pourquoi le Raspberry Pi ?\nAvec Linux et C.')
        with patch.object(lessons.notes_backend, '_run_provider', side_effect=RuntimeError('offline')):
            proposal = lessons.propose_note({'content': pasted})['proposal']
        self.assertEqual('new_course', proposal['mode'])
        self.assertNotEqual('Linux Essential Commands', proposal['course'])
        self.assertNotIn('Polycopié', proposal['content'])
        self.assertNotIn('\n+ 1\n', proposal['content'])
        self.assertIn('système embarqué ?\nC’est', proposal['content'])
        self.assertEqual(0, len(lessons.find_topic('Linux Essential Commands')) - 2)

    def test_apply_note_append_and_move_lesson(self):
        self.provider({'title': 'Docker', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Containers\n\nDocker runs containers.\n\n```bash\ndocker ps\n```'},
            {'subconcept': 'Networking', 'title': 'Networking',
             'content': '## Compose networks\n\nCompose creates networks.\n\n```yaml\nservices: {}\n```'},
        ]})
        created = lessons.generate_course({'topic': 'Docker'})
        target = created['lesson_id']
        original = lessons.response(target)['content']
        appended = lessons.apply_note({
            'mode': 'append_lesson', 'course': 'Docker', 'lesson_title': 'Volumes',
            'lesson_id': target, 'content': '- Use `docker volume ls` for volumes.',
        })
        self.assertEqual('appended', appended['action'])
        updated = lessons.response(target)['content']
        self.assertIn('## Volumes', updated)
        self.assertIn('docker volume ls', updated)
        self.assertEqual(original, (lessons.BACKUP_ROOT.rglob('*.md')).__next__().read_text(encoding='utf-8'))
        # Appending with a non-existent lesson id is refused.
        with self.assertRaises(ValueError):
            lessons.apply_note({'mode': 'append_lesson', 'course': 'Docker',
                                'lesson_title': 'X', 'lesson_id': 'missing', 'content': 'y'})
        # Append into a read-only capture is impossible (not in writable map).
        # Move the lesson into an existing course.
        moved = lessons.move_lesson({'id': target, 'course': 'Docker'})
        self.assertFalse(moved['moved'])
        second_id = created['lessons'][1]['id']
        moved = lessons.move_lesson({'id': second_id, 'course': 'Docker Deep Dive'})
        self.assertTrue(moved['moved'])
        self.assertEqual('Docker Deep Dive', moved['topic'])
        self.assertTrue((lessons.ROOT / 'docker-deep-dive' / 'course.json').exists())
        manifest = json.loads((lessons.ROOT / 'docker' / 'course.json').read_text(encoding='utf-8'))
        self.assertNotIn('02-networking.md', manifest['lessons'])
        self.assertEqual(1, len(lessons.find_topic('Docker')))
        # Move into existing course again.
        moved_back = lessons.move_lesson({'id': moved['lesson_id'], 'course': 'Docker'})
        self.assertEqual('Docker', moved_back['topic'])
        self.assertEqual(2, len(lessons.find_topic('Docker')))
        self.assertFalse((lessons.ROOT / 'docker-deep-dive').exists())

    def test_validate_filing_rejects_invented_ids_and_bad_courses(self):
        self.provider({'title': 'Docker', 'lessons': [
            {'subconcept': 'Basics', 'title': 'Basics',
             'content': '## Containers\n\nDocker runs containers.\n\n```bash\ndocker ps\n```'},
            {'subconcept': 'Networking', 'title': 'Networking',
             'content': '## Compose networks\n\nCompose creates networks.\n\n```yaml\nservices: {}\n```'},
        ]})
        lessons.generate_course({'topic': 'Docker'})
        actual = {e['id'] for e in lessons.lessons()}
        with patch.object(lessons.notes_backend, '_run_provider', return_value=(json.dumps({
            'mode': 'append_lesson', 'course': 'Docker', 'lesson_id': 'invented-id',
            'lesson_title': 'Note', 'related_lesson_ids': ['invented', 'also-fake'],
            'content': 'Some text.',
        }), 'mock')):
            proposal = lessons.propose_note({'content': 'Some text.'})['proposal']
        self.assertNotEqual('append_lesson', proposal['mode'])
        self.assertEqual('new_lesson', proposal['mode'])
        self.assertEqual([], proposal['related_lesson_ids'])
        self.assertEqual(actual, {e['id'] for e in lessons.lessons()})


if __name__ == '__main__':
    unittest.main()
