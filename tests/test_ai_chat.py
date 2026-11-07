"""Host contract tests: prompts, session separation, cancellation and persistence."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('aichat', Path(__file__).resolve().parents[1] / 'package/contents/code/aichat.py')
chat = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chat)


class FakeWire:
    def __init__(self):
        self.sent = []
        self.closed = False
    def send(self, value):
        self.sent.append(value)
    def close(self):
        self.closed = True


class HostTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.root_patch = patch.object(chat, 'ROOT', self.root)
        self.root_patch.start()
    def tearDown(self):
        self.root_patch.stop()
        self.tmp.cleanup()
    def session(self, provider='codex'):
        s = chat.Session(provider)
        s.wire = FakeWire()
        s.state['status'] = 'working'
        return s

    def test_command_approval_waits_for_explicit_answer_and_rejects_stale(self):
        s = self.session()
        s.event({'id': 12, 'method': 'item/commandExecution/requestApproval',
                 'params': {'command': 'touch example.txt', 'cwd': str(self.root)}}, 0)
        self.assertEqual(s.snapshot()['status'], 'waiting')
        self.assertEqual(s.wire.sent, [])
        s.answer({'id': 12, 'allow': False})
        self.assertEqual(s.wire.sent, [{'id': 12, 'result': {'decision': 'decline'}}])
        self.assertEqual(s.snapshot()['status'], 'working')
        with self.assertRaises(ValueError):
            s.answer({'id': 12, 'allow': True})

    def test_codex_question_maps_each_answer_and_preserves_other_prompts(self):
        s = self.session()
        for key in ('first', 'second'):
            s.event({'id': key, 'method': 'item/tool/requestUserInput',
                     'params': {'questions': [{'id': 'lang', 'question': 'Language?'}]}}, 0)
        s.answer({'id': 'first', 'allow': True, 'answers': {'lang': 'Russian'}})
        self.assertEqual(s.wire.sent[-1]['result'], {'answers': {'lang': {'answers': ['Russian']}}})
        self.assertEqual(s.snapshot()['status'], 'waiting')
        s.event({'method': 'serverRequest/resolved', 'params': {'requestId': 'second'}}, 0)
        self.assertEqual(s.snapshot()['status'], 'working')

    def test_codex_popup_question_tool_returns_user_choice(self):
        s = self.session()
        s.event({'id': 'ask', 'method': 'item/tool/call', 'params': {
            'tool': 'ask_user', 'arguments': {'questions': [{'id': 'choice', 'question': 'A or B?'}]}}}, 0)
        self.assertEqual(s.snapshot()['requests'][0]['questions'][0]['id'], 'choice')
        s.answer({'id': 'ask', 'allow': True, 'answers': {'choice': 'B'}})
        response = s.wire.sent[-1]['result']
        self.assertTrue(response['success'])
        self.assertEqual(json.loads(response['contentItems'][0]['text']), {'choice': 'B'})

    def test_legacy_chat_is_preserved_for_first_native_turn(self):
        (self.root / 'codex.json').write_text(json.dumps([{'role': 'user', 'text': 'My earlier task'}]))
        s = chat.Session('codex')
        self.assertEqual(s.snapshot()['legacyContext'][0]['text'], 'My earlier task')
        s.stop(clear=True)
        self.assertNotIn('legacyContext', s.snapshot())

    def test_claude_question_and_permission_roundtrip(self):
        s = self.session('claude')
        s.event({'type': 'control_request', 'request_id': 'q', 'request': {
            'subtype': 'can_use_tool', 'tool_name': 'AskUserQuestion',
            'input': {'questions': [{'question': 'Which?', 'options': [{'label': 'A'}]}]}}}, 0)
        s.answer({'id': 'q', 'allow': True, 'answers': {'0': 'A'}})
        response = s.wire.sent[-1]['response']
        self.assertEqual(response['request_id'], 'q')
        self.assertEqual(response['response']['updatedInput']['answers'], {'Which?': 'A'})

    def test_claude_stream_and_final_do_not_duplicate_text_after_thinking(self):
        s = self.session('claude')
        for ev in [
            {'type': 'message_start', 'message': {'id': 'm'}},
            {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking'}},
            {'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'text', 'text': ''}},
            {'type': 'content_block_delta', 'index': 1, 'delta': {'type': 'text_delta', 'text': 'Hello'}}]:
            s.event({'type': 'stream_event', 'event': ev}, 0)
        s.event({'type': 'assistant', 'message': {'id': 'm', 'content': [{'type': 'text', 'text': 'Hello'}]}}, 0)
        self.assertEqual([(m['role'], m['text']) for m in s.snapshot()['messages']], [('assistant', 'Hello')])

    def test_tool_summary_survives_result_and_tracks_duration(self):
        s = self.session('claude')
        s.event({'type': 'assistant', 'message': {'id': 'a', 'content': [{
            'type': 'tool_use', 'id': 'tool1', 'name': 'Bash',
            'input': {'command': 'pwd', 'description': 'Проверка папки'}}]}}, 0)
        row = s.snapshot()['messages'][0]
        self.assertEqual(row['summary'], 'Проверка папки')
        start = row['startedAt']
        s.event({'type': 'user', 'message': {'content': [{
            'type': 'tool_result', 'tool_use_id': 'tool1', 'content': '/tmp/project'}]}}, 0)
        row = s.snapshot()['messages'][0]
        self.assertEqual(row['summary'], 'Проверка папки')
        self.assertEqual(row['startedAt'], start)
        self.assertGreaterEqual(row['finishedAt'], start)
        self.assertIn('/tmp/project', row['text'])

    def test_claude_output_tokens_accumulate_across_messages(self):
        s = self.session('claude')
        for count in (12, 8):
            s.event({'type': 'stream_event', 'event': {'type': 'message_delta', 'usage': {'output_tokens': count}}}, 0)
            s.event({'type': 'stream_event', 'event': {'type': 'message_stop'}}, 0)
        self.assertEqual(s.snapshot()['outputTokens'], 20)

    def test_stop_closes_only_own_wire_ignores_late_events_and_keeps_resume_id(self):
        s = self.session()
        wire = s.wire
        s.state['sessionId'] = 'saved-thread'
        s.stop()
        s.event({'method': 'item/agentMessage/delta', 'params': {'itemId': 'late', 'delta': 'late answer'}}, 0)
        self.assertTrue(wire.closed)
        self.assertEqual(s.snapshot()['messages'], [])
        reopened = chat.Session('codex')
        self.assertEqual(reopened.snapshot()['sessionId'], 'saved-thread')
        self.assertEqual(reopened.snapshot()['status'], 'interrupted')
        s.stop(clear=True)
        self.assertEqual(s.snapshot()['sessionId'], '')

    def test_separate_histories_and_crash_recovery(self):
        a, b = self.session('claude'), self.session('codex')
        a.state['messages'] = [{'role': 'user', 'text': 'Claude only'}]
        a.changed(); b.changed()
        recovered = chat.Session('claude').snapshot()
        self.assertEqual(recovered['status'], 'interrupted')
        self.assertEqual(recovered['messages'][0]['text'], 'Claude only')
        self.assertEqual(chat.Session('codex').snapshot()['messages'], [])
        self.assertEqual(a.path.stat().st_mode & 0o777, 0o600)

    def test_image_snapshot_survives_source_removal_and_url_decoding(self):
        p = self.root / 'изображение пробел.png'
        p.write_bytes(b'\x89PNG\r\n\x1a\n')
        attachment = chat.image(p.as_uri())
        p.unlink()
        self.assertTrue(Path(attachment['path']).is_file())
        self.assertEqual(Path(attachment['path']).stat().st_mode & 0o777, 0o600)
        self.assertEqual(attachment['name'], p.name)

    def test_turn_failure_exposes_error_and_clears_prompts(self):
        s = self.session()
        s.event({'id': 1, 'method': 'item/fileChange/requestApproval', 'params': {}}, 0)
        s.event({'method': 'turn/completed', 'params': {'turn': {'status': 'failed', 'error': {'message': 'rate limit'}}}}, 0)
        self.assertEqual(s.snapshot()['status'], 'error')
        self.assertEqual(s.snapshot()['error'], 'rate limit')
        self.assertEqual(s.snapshot()['requests'], [])

    def test_workspace_change_cannot_silently_reuse_old_session(self):
        s = self.session()
        s.state.update(status='idle', sessionId='thread', cwd='/different-project')
        with self.assertRaisesRegex(ValueError, 'новый чат'):
            s.send({'cwd': str(self.root), 'text': 'hello'})
        self.assertEqual(s.snapshot()['messages'], [])


if __name__ == '__main__':
    unittest.main()
