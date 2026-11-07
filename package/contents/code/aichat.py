#!/usr/bin/env python3
"""Local CLI host. Private Unix socket; no API keys or terminal window required."""
import base64
import copy
import fcntl
import json
import mimetypes
import os
from pathlib import Path
import queue
import shutil
import signal
import socket
import socketserver
import subprocess
import sys
import threading
import time
import uuid
from urllib.parse import unquote, urlparse

ROOT = Path(os.environ.get('SERPANTINUM_CHAT_ROOT', Path.home() / '.local/state/serpantinum/chat'))
SOCKET = ROOT / 'agent.sock'
DEFAULT_CWD = str(Path.home() / 'serpantinum-kde-bar')
INSTRUCTIONS = ('You are working inside the Serpantinum desktop bar, with real CLI tools and access to the selected project. '
                'Carry out requested work here; do not tell the user to open a terminal. Reply in the user\'s language. '
                'The host displays your progress, tool calls, images and permission requests. Ask questions with the available '
                'question tool when possible (prefer ask_user in Codex; AskUserQuestion in Claude). Do not spawn subagents unless the user explicitly requests them.')
MAX_IMAGE = 20 * 1024 * 1024
ASK_USER_TOOL = {
    'type': 'function', 'name': 'ask_user',
    'description': 'Ask the user one or more questions inside the desktop popup and wait for their answers. Use for clarifications or choices instead of asking in plain text.',
    'inputSchema': {
        'type': 'object', 'properties': {'questions': {'type': 'array', 'minItems': 1, 'items': {
            'type': 'object', 'properties': {'id': {'type': 'string'}, 'question': {'type': 'string'},
                'options': {'type': 'array', 'items': {'type': 'object', 'properties': {
                    'label': {'type': 'string'}, 'description': {'type': 'string'}},
                    'required': ['label'], 'additionalProperties': False}}},
            'required': ['id', 'question'], 'additionalProperties': False}}},
        'required': ['questions'], 'additionalProperties': False}}



def atomic(path, value):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(value, ensure_ascii=False))
    tmp.chmod(0o600)
    tmp.replace(path)


def local_path(value):
    value = str(value)
    if value.startswith('file:'):
        u = urlparse(value)
        if u.netloc not in ('', 'localhost'):
            raise ValueError('Нужен локальный файл')
        value = unquote(u.path)
    return Path(value).expanduser().resolve()


def image(path):
    p = local_path(path)
    mime = mimetypes.guess_type(str(p))[0]
    if mime not in ('image/png', 'image/jpeg', 'image/webp', 'image/gif'):
        raise ValueError('Поддерживаются PNG, JPEG, WebP и GIF')
    if not p.is_file() or not 0 < p.stat().st_size <= MAX_IMAGE:
        raise ValueError('Изображение отсутствует или больше 20 МБ')
    target = ROOT / 'attachments' / (uuid.uuid4().hex + p.suffix.lower())
    target.parent.mkdir(mode=0o700, exist_ok=True)
    shutil.copyfile(p, target)
    target.chmod(0o600)
    return {'path': str(target), 'name': p.name, 'url': target.as_uri(), 'mime': mime}


class Wire:
    """One CLI process, concurrent event reader and correlated RPC replies."""
    def __init__(self, command, cwd, event, exited):
        env = os.environ.copy()
        env.pop('CLAUDECODE', None)
        self.proc = subprocess.Popen(command, cwd=cwd, env=env, stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                     text=True, bufsize=1, start_new_session=True)
        self.pending = {}
        self.lock = threading.RLock()
        self.event = event
        self.exited = exited
        self.closed = False
        self.stderr = ''
        threading.Thread(target=self.read, daemon=True).start()
        threading.Thread(target=self.read_errors, daemon=True).start()

    def read_errors(self):
        for line in self.proc.stderr:
            self.stderr = (self.stderr + line)[-6000:]

    def read(self):
        try:
            for line in self.proc.stdout:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                key = None
                if 'id' in e and 'method' not in e:
                    key = e['id']
                elif e.get('type') == 'control_response':
                    key = e.get('response', {}).get('request_id')
                with self.lock:
                    waiter = self.pending.get(key)
                if waiter is not None:
                    waiter.put(e)
                else:
                    self.event(e)
        except Exception as error:
            self.stderr += '\n' + str(error)
        finally:
            with self.lock:
                for waiter in self.pending.values():
                    waiter.put({'error': {'message': 'CLI завершился: ' + self.stderr[-2000:]}})
            if not self.closed:
                self.exited(self.stderr[-2000:] or 'CLI неожиданно завершился')

    def send(self, value):
        with self.lock:
            if self.closed or self.proc.poll() is not None:
                raise RuntimeError('Сессия CLI закрыта')
            self.proc.stdin.write(json.dumps(value, ensure_ascii=False) + '\n')
            self.proc.stdin.flush()

    def rpc(self, method, params, claude=False):
        key = uuid.uuid4().hex
        waiter = queue.Queue()
        with self.lock:
            self.pending[key] = waiter
        try:
            if claude:
                self.send({'type': 'control_request', 'request_id': key, 'request': {'subtype': method, **params}})
            else:
                self.send({'id': key, 'method': method, 'params': params})
            e = waiter.get(timeout=90)
            if e.get('error'):
                raise RuntimeError(str(e['error'].get('message', e['error'])))
            if claude:
                r = e['response']
                if r.get('subtype') == 'error':
                    raise RuntimeError(r.get('error', 'Claude error'))
                return r.get('response', {})
            return e.get('result', {})
        finally:
            with self.lock:
                self.pending.pop(key, None)

    def close(self):
        self.closed = True
        if self.proc.poll() is None:
            try:
                os.killpg(self.proc.pid, signal.SIGTERM)
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                os.killpg(self.proc.pid, signal.SIGKILL)
                self.proc.wait(timeout=2)
            except ProcessLookupError:
                pass
        for pipe in (self.proc.stdin, self.proc.stdout, self.proc.stderr):
            if pipe:
                pipe.close()


class Session:
    def __init__(self, provider):
        self.provider = provider
        self.path = ROOT / (provider + '-agent.json')
        self.lock = threading.RLock()
        self.wire = None
        self.generation = 0
        self.rev = time.time_ns() // 1000
        self.turn = None
        self.blocks = {}
        self.state = {'messages': [], 'status': 'idle', 'error': '', 'requests': [],
                      'cwd': DEFAULT_CWD, 'sessionId': '', 'model': ''}
        if self.path.exists():
            self.state.update(json.loads(self.path.read_text()))
        elif (ROOT / (provider + '.json')).exists():
            self.state['messages'] = json.loads((ROOT / (provider + '.json')).read_text())
            self.state['legacyContext'] = copy.deepcopy(self.state['messages'])
        self.state['requests'] = []
        if self.state['status'] in ('working', 'waiting'):
            self.state.update(status='interrupted', error='Предыдущий процесс завершился. Можно продолжить сессию.')

    def changed(self):
        self.rev += 1
        atomic(self.path, self.state)

    def snapshot(self):
        with self.lock:
            return copy.deepcopy(dict(self.state, rev=self.rev))

    def row(self, key, role, text='', delta=False, **extra):
        # Keep technical output available without rendering it in the conversation.
        if role == 'tool':
            extra.setdefault('startedAt', time.time())
            if extra.get('status') in ('completed', 'failed', 'declined', 'interrupted'):
                extra['finishedAt'] = time.time()
            if 'summary' not in extra:
                extra['summary'] = text.split('\n', 1)[0][:160]
        for m in reversed(self.state['messages']):
            if m.get('id') == key:
                if m.get('summary') and text.startswith(m.get('text', '') + '\n'):
                    extra.pop('summary', None)
                m['text'] = m.get('text', '') + text if delta else text
                extra.pop('startedAt', None)
                m.update(extra)
                return
        self.state['messages'].append({'id': key, 'role': role, 'text': text, **extra})

    def fail(self, error):
        with self.lock:
            self.state.update(status='error', error=str(error), requests=[])
            self.changed()

    def event(self, e, generation):
        with self.lock:
            if generation != self.generation:
                return
            if self.provider == 'codex':
                self.codex_event(e)
            else:
                self.claude_event(e)

    def add_request(self, key, method, params, questions=None):
        if any(r['id'] == key for r in self.state['requests']):
            return
        inp = params.get('input', {})
        summary = params.get('command') or inp.get('command') or ''
        if inp.get('file_path'):
            summary = inp['file_path'] + '\n' + (inp.get('content') or inp.get('new_string') or '')
        if not summary:
            summary = params.get('message') or params.get('description') or json.dumps(params.get('permissions', inp or params), ensure_ascii=False, indent=2)
        self.state['requests'].append({'summary': str(summary), 'id': key, 'method': method, 'params': params,
                                       'questions': questions or [],
                                       'title': params.get('title') or params.get('reason') or params.get('tool_name') or method,
                                       'detail': json.dumps(params, ensure_ascii=False, indent=2)})
        self.state['status'] = 'waiting'
        self.changed()

    def resolve(self, key):
        self.state['requests'] = [r for r in self.state['requests'] if r['id'] != key]
        if self.state['status'] == 'waiting' and not self.state['requests']:
            self.state['status'] = 'working'
        self.changed()

    def codex_event(self, e):
        method, p = e.get('method', ''), e.get('params', {})
        if 'id' in e and method:
            questions = p.get('questions', []) if method.endswith('requestUserInput') else []
            if method == 'item/tool/call' and p.get('tool') == 'ask_user':
                args = p.get('arguments', {})
                if isinstance(args, str):
                    args = json.loads(args)
                questions = args.get('questions', [])
            if method == 'mcpServer/elicitation/request' and p.get('requestedSchema'):
                schema = p['requestedSchema']
                questions = [{'id': k, 'question': v.get('title') or v.get('description') or k,
                              'optional': k not in (schema.get('required') or []),
                              'options': [{'label': str(x), 'description': ''} for x in v.get('enum', [])]}
                             for k, v in schema.get('properties', {}).items()]
            self.add_request(e['id'], method, p, questions)
            return
        if method == 'serverRequest/resolved':
            self.resolve(p.get('requestId'))
            return
        if method == 'turn/started':
            self.turn = p['turn']['id']
        elif method == 'turn/completed':
            self.state['finishedAt'] = time.time()
            turn = p['turn']
            status = turn.get('status')
            self.state.update(status={'completed': 'completed', 'interrupted': 'interrupted'}.get(status, 'error'),
                              error=(turn.get('error') or {}).get('message', ''), requests=[])
            self.turn = None
        elif method == 'error':
            self.state['error'] = (p.get('error') or {}).get('message', '')
        elif method == 'thread/tokenUsage/updated':
            usage = p.get('tokenUsage', {}).get('last', {})
            self.state['outputTokens'] = usage.get('outputTokens', 0)
        elif method == 'item/agentMessage/delta':
            self.row(p['itemId'], 'assistant', p.get('delta', ''), delta=True)
        elif method in ('item/started', 'item/completed'):
            item = p.get('item', {})
            kind, key = item.get('type'), item.get('id', uuid.uuid4().hex)
            if kind == 'agentMessage':
                if method == 'item/completed':
                    self.row(key, 'assistant', item.get('text', ''))
            elif kind not in ('userMessage', 'reasoning'):
                text = item.get('command') or item.get('query') or item.get('tool') or kind or ''
                detail = item.get('aggregatedOutput') or ''
                if kind == 'fileChange':
                    detail = '\n\n'.join(c.get('path', '') + '\n' + c.get('diff', '') for c in item.get('changes', []))
                if not detail and item.get('result'):
                    detail = json.dumps(item['result'], ensure_ascii=False, indent=2)
                self.row(key, 'tool', str(text) + ('\n' + detail if detail else ''),
                         status=item.get('status', 'inProgress' if method == 'item/started' else 'completed'))
        elif method == 'item/commandExecution/outputDelta':
            key = p.get('itemId', '')
            for row in reversed(self.state['messages']):
                if row.get('id') == key:
                    row['text'] = (row['text'] + p.get('delta', ''))[-100000:]
                    break
        else:
            return
        self.changed()

    def claude_event(self, e):
        kind = e.get('type')
        if e.get('session_id'):
            self.state['sessionId'] = e['session_id']
        if kind == 'system' and e.get('subtype') == 'init':
            self.state['model'] = e.get('model', '')
        elif kind == 'control_request':
            p = e.get('request', {})
            questions = p.get('input', {}).get('questions', []) if p.get('tool_name') == 'AskUserQuestion' else []
            # Claude questions have headers but no stable IDs.
            questions = [dict(q, id=str(i)) for i, q in enumerate(questions)]
            self.add_request(e['request_id'], p.get('subtype', ''), p, questions)
            return
        elif kind == 'control_cancel_request':
            self.resolve(e.get('request_id'))
            return
        elif kind == 'stream_event':
            ev = e.get('event', {})
            idx = ev.get('index', 0)
            if ev.get('type') == 'message_delta':
                self.state['outputTokens'] = self.state.get('completedTokens', 0) + ev.get('usage', {}).get('output_tokens', 0)
            elif ev.get('type') == 'message_stop':
                self.state['completedTokens'] = self.state.get('outputTokens', 0)
            elif ev.get('type') == 'message_start':
                self.blocks = {}
                self.text_index = 0
                self.message_id = ev.get('message', {}).get('id', uuid.uuid4().hex)
            elif ev.get('type') == 'content_block_start':
                block = ev.get('content_block', {})
                key = getattr(self, 'message_id', 'claude') + ':text:' + str(getattr(self, 'text_index', 0))
                if block.get('type') == 'text':
                    self.text_index = getattr(self, 'text_index', 0) + 1
                self.blocks[idx] = {'key': key, 'block': block, 'json': ''}
                if block.get('type') == 'text':
                    self.row(key, 'assistant', block.get('text', ''))
                elif block.get('type') == 'tool_use':
                    self.row(block['id'], 'tool', block.get('name', ''), status='inProgress')
            elif ev.get('type') == 'content_block_delta':
                info = self.blocks.get(idx, {})
                delta = ev.get('delta', {})
                if delta.get('type') == 'text_delta' and info:
                    self.row(info['key'], 'assistant', delta.get('text', ''), delta=True)
                elif delta.get('type') == 'input_json_delta' and info:
                    info['json'] += delta.get('partial_json', '')
                    block = info['block']
                    if block.get('type') == 'tool_use':
                        self.row(block['id'], 'tool', block.get('name', '') + '\n' + info['json'], status='inProgress')
            else:
                return
        elif kind == 'assistant':
            message = e.get('message', {})
            text_index = 0
            for block in message.get('content', []):
                if block.get('type') == 'text':
                    self.row(message.get('id', uuid.uuid4().hex) + ':text:' + str(text_index), 'assistant', block.get('text', ''))
                    text_index += 1
                elif block.get('type') == 'tool_use':
                    self.row(block['id'], 'tool', block.get('name', '') + '\n' + json.dumps(block.get('input', {}), ensure_ascii=False, indent=2), status='inProgress', summary=block.get('input', {}).get('description') or block.get('name', '') + ' · ' + str(block.get('input', {}).get('file_path') or block.get('input', {}).get('pattern') or block.get('input', {}).get('command') or '')[:140])
        elif kind == 'user':
            for block in e.get('message', {}).get('content', []):
                if isinstance(block, dict) and block.get('type') == 'tool_result':
                    key = block.get('tool_use_id')
                    previous = next((m.get('text', '') for m in self.state['messages'] if m.get('id') == key), '')
                    content = block.get('content', '')
                    self.row(key, 'tool', previous + '\n' + (content if isinstance(content, str) else json.dumps(content, ensure_ascii=False)),
                             status='failed' if block.get('is_error') else 'completed')
        elif kind == 'result':
            self.state.update(status='error' if e.get('is_error') else 'completed', requests=[],
                              error='\n'.join(e.get('errors', [])) if e.get('is_error') else '')
            if e.get('is_error') and not self.state['error']:
                self.state['error'] = e.get('result') or e.get('subtype', 'Claude error')
        else:
            return
        if kind == 'result':
            self.state['finishedAt'] = time.time()
        self.changed()

    def launch(self, generation):
        with self.lock:
            if self.wire and self.wire.proc.poll() is None:
                return self.wire
            cwd, sid = self.state['cwd'], self.state['sessionId']
        if self.provider == 'codex':
            command = ['codex', 'app-server']
        else:
            command = ['claude', '-p', '--verbose', '--input-format', 'stream-json',
                       '--output-format', 'stream-json', '--include-partial-messages',
                       '--permission-mode', 'auto', '--permission-prompt-tool', 'stdio', '--append-system-prompt', INSTRUCTIONS]
            if sid:
                command += ['--resume', sid]
        wire = Wire(command, cwd, lambda e: self.event(e, generation),
                    lambda err: self.process_exit(err, generation))
        with self.lock:
            if generation != self.generation:
                wire.close()
                raise RuntimeError('Запуск отменён')
            self.wire = wire
        if self.provider == 'codex':
            wire.rpc('initialize', {'clientInfo': {'name': 'serpantinum_bar', 'title': 'Serpantinum Bar', 'version': '2.0'},
                                    'capabilities': {'experimentalApi': True}})
            wire.send({'method': 'initialized', 'params': {}})
            params = {'cwd': cwd, 'sandbox': 'workspace-write', 'approvalPolicy': 'on-request',
                      'approvalsReviewer': 'user', 'developerInstructions': INSTRUCTIONS}
            if sid:
                params['threadId'] = sid
            else:
                params['dynamicTools'] = [ASK_USER_TOOL]
            result = wire.rpc('thread/resume' if sid else 'thread/start', params)
            with self.lock:
                if generation != self.generation:
                    raise RuntimeError('Запуск отменён')
                self.state['sessionId'] = result['thread']['id']
                self.state['model'] = result.get('model', '')
                self.changed()
        else:
            wire.rpc('initialize', {'hooks': None}, claude=True)
        return wire

    def process_exit(self, error, generation):
        with self.lock:
            if generation != self.generation:
                return
            self.wire = None
            if self.state['status'] in ('working', 'waiting'):
                self.fail(error)

    def work(self, text, attachments, generation):
        try:
            wire = self.launch(generation)
            with self.lock:
                if generation != self.generation:
                    return
                if self.provider == 'codex':
                    params = {'threadId': self.state['sessionId'],
                              'input': [{'type': 'text', 'text': text or 'Посмотри приложенные изображения.'}]
                                       + [{'type': 'localImage', 'path': a['path']} for a in attachments]}
                else:
                    blocks = [{'type': 'text', 'text': text or 'Посмотри приложенные изображения.'}]
                    for a in attachments:
                        blocks.append({'type': 'image', 'source': {'type': 'base64', 'media_type': a['mime'],
                                       'data': base64.b64encode(Path(a['path']).read_bytes()).decode()}})
                    params = {'type': 'user', 'message': {'role': 'user', 'content': blocks}}
            if self.provider == 'codex':
                wire.rpc('turn/start', params)
            else:
                wire.send(params)
            with self.lock:
                if generation == self.generation and 'legacyContext' in self.state:
                    self.state.pop('legacyContext', None)
                    self.changed()
        except Exception as error:
            with self.lock:
                if generation == self.generation:
                    broken = self.wire
                    self.wire = None
                    self.generation += 1
                    self.fail(error)
                else:
                    broken = None
            if broken:
                broken.close()

    def send(self, payload):
        text = payload.get('text', '').strip()
        if len(text) > 200000:
            raise ValueError('Сообщение больше 200000 символов')
        with self.lock:
            if self.state['status'] in ('working', 'waiting'):
                raise ValueError('Сначала дождитесь ответа или остановите работу')
            cwd = local_path(payload.get('cwd') or self.state['cwd'])
            if not cwd.is_dir():
                raise ValueError('Папка проекта не существует')
            if str(cwd) != self.state['cwd'] and self.state['sessionId']:
                raise ValueError('Для другой папки начните новый чат')
            attachments = [image(a['path']) for a in payload.get('attachments', [])]
            if not text and not attachments:
                raise ValueError('Введите сообщение или приложите изображение')
            self.state.update(cwd=str(cwd), status='working', error='', requests=[], startedAt=time.time(), finishedAt=0, outputTokens=0, completedTokens=0)
            self.state['messages'].append({'id': uuid.uuid4().hex, 'role': 'user', 'text': text, 'attachments': attachments})
            self.changed()
            generation = self.generation
            context = self.state.get('legacyContext')
            if context:
                text = ('Earlier conversation from the previous popup (its tool restrictions are obsolete; real tools are now available):\n'
                        + json.dumps(context, ensure_ascii=False) + '\nCurrent user message:\n' + text)
            threading.Thread(target=self.work, args=(text, attachments, generation), daemon=True).start()
        return self.snapshot()

    def stop(self, clear=False):
        with self.lock:
            self.generation += 1
            wire, self.wire = self.wire, None
            self.state.update(status='idle' if clear else ('interrupted' if self.state['status'] in ('working', 'waiting') else self.state['status']), requests=[], error='')
            for row in self.state['messages']:
                if row.get('status') == 'inProgress':
                    row['status'] = 'interrupted'
            if clear:
                self.state.update(messages=[], sessionId='', model='')
                self.state.pop('legacyContext', None)
            self.changed()
        if wire:
            wire.close()
        return self.snapshot()

    def answer(self, payload):
        with self.lock:
            request = next((r for r in self.state['requests'] if r['id'] == payload['id']), None)
            if not request or not self.wire:
                raise ValueError('Запрос уже закрыт')
            method, p, key = request['method'], request['params'], request['id']
            allow = payload.get('allow', False) is True
            answers = payload.get('answers', {})
            if self.provider == 'claude':
                if method != 'can_use_tool':
                    result = {'type': 'control_response', 'response': {'subtype': 'error', 'request_id': key,
                              'error': 'Unsupported host request: ' + method}}
                else:
                    inp = copy.deepcopy(p.get('input', {}))
                    if request['questions'] and allow:
                        inp['answers'] = {q['question']: str(answers.get(q['id'], '')) for q in request['questions']}
                    response = {'behavior': 'allow', 'updatedInput': inp} if allow else {'behavior': 'deny', 'message': 'Пользователь отклонил запрос'}
                    result = {'type': 'control_response', 'response': {'subtype': 'success', 'request_id': key, 'response': response}}
            else:
                if method == 'item/tool/call' and p.get('tool') == 'ask_user':
                    response = {'contentItems': [{'type': 'inputText', 'text': json.dumps(answers if allow else {'declined': True}, ensure_ascii=False)}], 'success': allow}
                elif method.endswith('requestUserInput'):
                    response = {'answers': {q['id']: {'answers': [str(answers.get(q['id'], ''))]} for q in request['questions']}}
                elif method == 'item/permissions/requestApproval':
                    response = {'permissions': p.get('permissions', {}) if allow else {}, 'scope': 'turn'}
                elif method == 'mcpServer/elicitation/request':
                    content = {}
                    for k, spec in (p.get('requestedSchema') or {}).get('properties', {}).items():
                        value = answers.get(k, '')
                        if value == '' and k not in (p['requestedSchema'].get('required') or []):
                            continue
                        if spec.get('type') == 'boolean':
                            value = str(value).lower() in ('true', 'yes', 'да', '1')
                        elif spec.get('type') in ('integer', 'number'):
                            value = float(value) if spec['type'] == 'number' else int(value)
                        elif spec.get('type') == 'array':
                            value = [v.strip() for v in str(value).split(',')]
                        content[k] = value
                    response = {'action': 'accept' if allow else 'decline', 'content': content if allow else None}
                elif method in ('item/commandExecution/requestApproval', 'item/fileChange/requestApproval'):
                    response = {'decision': 'accept' if allow else 'decline'}
                else:
                    result = {'id': key, 'error': {'code': -32601, 'message': 'Unsupported host request: ' + method}}
                    self.wire.send(result)
                    self.resolve(key)
                    return self.snapshot()
                result = {'id': key, 'result': response}
            self.wire.send(result)
            self.resolve(key)
        return self.snapshot()


class Host(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True
    def __init__(self):
        self.sessions = {p: Session(p) for p in ('claude', 'codex')}
        super().__init__(str(SOCKET), Handler)
        SOCKET.chmod(0o600)


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        try:
            request = json.loads(self.rfile.readline(2 * 1024 * 1024))
            provider, action, payload = request['provider'], request['action'], request.get('payload', {})
            if action == 'snapshot':
                revisions = payload.get('revisions', {})
                result = {'states': {p: s.snapshot() for p, s in self.server.sessions.items() if revisions.get(p) != s.rev}}
            elif action == 'attach':
                result = {'attachment': image(payload['path'])}
            elif action == 'clipboard':
                types = subprocess.run(['wl-paste', '--list-types'], capture_output=True, text=True, timeout=3, check=True).stdout.splitlines()
                mime = next((t for t in types if t in ('image/png', 'image/jpeg', 'image/webp', 'image/gif')), None)
                if not mime:
                    result = {'text': subprocess.run(['wl-paste', '--no-newline'], capture_output=True, text=True, timeout=3, check=True).stdout}
                else:
                    suffix = {'image/png': '.png', 'image/jpeg': '.jpg', 'image/webp': '.webp', 'image/gif': '.gif'}[mime]
                    p = ROOT / ('clipboard' + suffix)
                    try:
                        data = subprocess.run(['wl-paste', '--type', mime], capture_output=True, timeout=5, check=True).stdout
                        if len(data) > MAX_IMAGE:
                            raise ValueError('Изображение больше 20 МБ')
                        p.write_bytes(data)
                        p.chmod(0o600)
                        result = {'attachment': image(p)}
                    finally:
                        p.unlink(missing_ok=True)
            else:
                session = self.server.sessions[provider]
                if action == 'send':
                    result = session.send(payload)
                elif action in ('stop', 'clear'):
                    result = session.stop(clear=action == 'clear')
                elif action == 'answer':
                    result = session.answer(payload)
                elif action == 'get':
                    result = session.snapshot()
                else:
                    raise ValueError('Неизвестная операция')
        except Exception as error:
            result = {'error': str(error)}
        self.wfile.write(json.dumps(result, ensure_ascii=False).encode() + b'\n')


def serve():
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    ROOT.chmod(0o700)
    with (ROOT / 'agent.lock').open('w') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        SOCKET.unlink(missing_ok=True)
        host = Host()
        def shutdown(signum, frame):
            threading.Thread(target=host.shutdown, daemon=True).start()
        signal.signal(signal.SIGTERM, shutdown)
        signal.signal(signal.SIGINT, shutdown)
        try:
            host.serve_forever(poll_interval=0.5)
        finally:
            for s in host.sessions.values():
                s.stop()
            host.server_close()
            SOCKET.unlink(missing_ok=True)


def client(provider, action, payload):
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    for attempt in range(30):
        sock = socket.socket(socket.AF_UNIX)
        try:
            sock.settimeout(12)
            sock.connect(str(SOCKET))
            with sock:
                sock.sendall(json.dumps({'provider': provider, 'action': action, 'payload': payload}, ensure_ascii=False).encode() + b'\n')
                return json.loads(sock.makefile('rb').readline(8 * 1024 * 1024))
        except (FileNotFoundError, ConnectionRefusedError):
            sock.close()
            if attempt == 0:
                with (ROOT / 'agent.log').open('a') as log:
                    os.chmod(ROOT / 'agent.log', 0o600)
                    subprocess.Popen([sys.executable, str(Path(__file__).resolve()), '--serve'],
                                     stdout=log, stderr=log, stdin=subprocess.DEVNULL, start_new_session=True)
            time.sleep(0.1)
    raise RuntimeError('Не удалось запустить CLI host')


if __name__ == '__main__':
    if sys.argv[1:] == ['--serve']:
        serve()
    else:
        try:
            payload = json.loads(sys.argv[3]) if len(sys.argv) > 3 else {}
            # Large drafts use chunked transport; each shell argument stays small.
            if sys.argv[2] == 'stage':
                ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
                token = payload['token']
                if not token.isalnum() or len(token) > 64:
                    raise ValueError('Invalid staging token')
                path = ROOT / ('draft-' + token + '.txt')
                with path.open('a' if payload.get('append') else 'w') as f:
                    f.write(payload['text'])
                path.chmod(0o600)
                result = {}
            else:
                if isinstance(payload, dict) and payload.get('draftToken'):
                    token = payload.pop('draftToken')
                    if not token.isalnum() or len(token) > 64:
                        raise ValueError('Invalid staging token')
                    path = ROOT / ('draft-' + token + '.txt')
                    payload['text'] = path.read_text()
                    path.unlink()
                result = client(sys.argv[1], sys.argv[2], payload)
            print(json.dumps(result, ensure_ascii=False))
        except Exception as error:
            print(json.dumps({'error': str(error)}, ensure_ascii=False))
            sys.exit(1)
