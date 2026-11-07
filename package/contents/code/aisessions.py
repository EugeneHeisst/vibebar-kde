#!/usr/bin/env python3
"""Discover actual CLI agents and open their existing conversation."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import shutil
import shlex
import fcntl
import termios
import time
import barsettings


def provider_executable(provider):
    configured = barsettings.provider(provider)
    command = shlex.split(configured['command']) if configured else [provider]
    executable = shutil.which(os.path.expanduser(command[0]))
    if not executable:
        for directory in ('.local/bin', '.npm-global/bin', '.opencode/bin', '.cargo/bin'):
            candidate = Path.home()/directory/command[0]
            if candidate.is_file() and os.access(candidate, os.X_OK):
                executable = str(candidate); break
    if not executable and provider == 'opencode':
        candidate = Path.home() / '.opencode/bin/opencode'
        if candidate.is_file() and os.access(candidate, os.X_OK):
            executable = str(candidate)
    return executable


def agents(provider):
    result = []
    executable_name = Path(provider_executable(provider) or provider).name
    for proc in Path('/proc').iterdir():
        if not proc.name.isdigit():
            continue
        try:
            if proc.stat().st_uid != os.getuid():
                continue
            args = (proc / 'cmdline').read_bytes().decode().rstrip('\0').split('\0')
            exe = str((proc / 'exe').resolve())
            if not args or not (Path(exe).name == executable_name or (provider == 'claude' and '/claude/versions/' in exe)):
                continue
            if any(x in ' '.join(args) for x in ('bg-pty-host', '--bg-spare')) or any(x in args[1:] for x in ('daemon', 'attach', '--version', '--help')):
                continue
            pid = int(proc.name)
            ancestry = []
            parent = pid
            hosted = background = False
            for _ in range(24):
                if parent <= 1:
                    break
                ancestor = Path('/proc') / str(parent)
                cmd = (ancestor / 'cmdline').read_bytes().decode().replace('\0', ' ')
                hosted |= 'aichat.py --serve' in cmd or ('tmux' in cmd and 'serpantinum-ai' in cmd)
                background |= 'bg-pty-host' in cmd
                ancestry.append(parent)
                parent = int((ancestor / 'status').read_text().split('PPid:')[1].splitlines()[0])
            if '--managed-daemon' in args or ('app-server' in args and not hosted):
                continue
            sid = args[args.index('--session-id') + 1] if '--session-id' in args else ''
            cwd = str((proc / 'cwd').resolve())
            result.append({'pid': pid, 'provider': provider, 'cwd': cwd, 'sessionId': sid,
                           'kind': 'popup' if hosted else 'background' if background and sid else 'terminal',
                           'ancestors': ancestry})
        except (OSError, ValueError, IndexError):
            continue
    return sorted(result, key=lambda a: a['pid'])


def attach_embedded(provider, pid):
    agent = next((a for a in agents(provider) if a['pid'] == pid), None)
    if not agent or agent['kind'] != 'background' or not agent['sessionId']:
        raise ValueError('Фоновая сессия уже завершилась или недоступна')
    executable = shutil.which('claude')
    if not executable:
        raise ValueError('Claude CLI не найден')
    os.chdir(agent['cwd'])
    os.environ.pop('CLAUDECODE', None)
    os.execv(executable, [executable, 'attach', agent['sessionId'].split('-')[0]])


def native_chat(provider):
    """Keep native TUIs alive across popup closes and Plasma reloads."""
    root = Path.home() / '.local/state/serpantinum/chat'
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    env = os.environ.copy()
    env.pop('TMUX', None)
    env.pop('CLAUDECODE', None)
    env['TERM'] = 'xterm-256color'
    env['PATH'] = ':'.join(str(Path.home()/p) for p in ('.local/bin','.npm-global/bin','.opencode/bin','.cargo/bin')) + ':' + env.get('PATH','/usr/bin')
    tmux = [shutil.which('tmux') or str(Path.home()/'.local/bin/tmux'), '-L', 'serpantinum-ai']
    with (root / 'native-server.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        # Put the server in its own user service: Plasma's KillMode=control-group
        # otherwise kills tmux and every embedded CLI on a shell restart.
        if subprocess.run(['systemctl', '--user', 'is-active', '--quiet', 'serpantinum-ai-tmux.service']).returncode:
            subprocess.run(['systemd-run', '--user', '--unit=serpantinum-ai-tmux', '--collect', '--setenv=PATH='+env['PATH'],
                            '--', tmux[0], '-L', 'serpantinum-ai', '-D'], env=env, check=True,
                           stdout=subprocess.DEVNULL)
            for _ in range(100):
                if subprocess.run(tmux + ['show-options', '-s'], env=env,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                    break
                time.sleep(0.02)
            else:
                raise ValueError('Не удалось запустить службу терминала. Откройте чат повторно.')
        subprocess.run(tmux + ['set-environment', '-g', 'PATH', env['PATH']], env=env, check=True)
        running = subprocess.run(tmux + ['has-session', '-t', provider], env=env,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
        if not running:
            # The Chat tab owns its CLI, just like Codex. Background sessions
            # are attached only when explicitly selected from the agents list.
            state = {}
            if provider in ('codex', 'claude'):
                import aichat
                state = aichat.client(provider, 'get', {})
            if state.get('status') in ('working', 'waiting'):
                raise ValueError('Агент выполняет задачу. Дождитесь её завершения перед подключением нового интерфейса.')
            if provider in ('codex', 'claude'):
                aichat.client(provider, 'stop', {})
            executable = provider_executable(provider)
            if not executable:
                raise ValueError(provider + ' CLI не найден')
            sid = state.get('sessionId')
            configured = barsettings.provider(provider)
            command = [executable] + (shlex.split(configured['command'])[1:] if configured else [])
            if provider == 'claude':
                command += ['--permission-mode', 'auto']
                if sid:
                    command += ['--resume', sid]
            elif provider == 'codex' and sid:
                command += ['resume', sid]
            cwd = state.get('cwd') or str(Path.home())
            subprocess.run(tmux + ['new-session', '-d', '-s', provider, '-c', cwd,
                                    '-x', '90', '-y', '30', shlex.join(command)], env=env, check=True)
            subprocess.run(tmux + ['set-option', '-t', provider, 'status', 'off'], env=env, check=True)
            subprocess.run(tmux + ['set-option', '-t', provider, 'history-limit', '20000'], env=env, check=True)
    # Forward wheel events to each native TUI, including fullscreen Claude.
    for key, button in [('WheelUpPane', 64), ('WheelDownPane', 65)]:
        subprocess.run(tmux + ['bind-key', '-T', 'root', key, 'send-keys', '-l',
                               f'\x1b[<{button};5;5M'], env=env, check=True)
    subprocess.run(tmux + ['set-option', '-t', provider, 'mouse', 'on'], env=env, check=True)
    # Ctrl+S must not suspend the outer PTY (which looks like a dead chat).
    if sys.stdin.isatty():
        attrs = termios.tcgetattr(sys.stdin.fileno())
        attrs[0] &= ~(termios.IXON | termios.IXOFF)
        termios.tcsetattr(sys.stdin.fileno(), termios.TCSANOW, attrs)
    os.execvpe('tmux', tmux + ['attach-session', '-t', provider], env)


def open_agent(provider, pid):
    agent = next((a for a in agents(provider) if a['pid'] == pid), None)
    if not agent:
        raise ValueError('Агент уже завершил работу. Обновите список.')
    if agent['kind'] == 'popup':
        return {'popup': True}
    if agent['kind'] == 'background':
        subprocess.Popen(['kitty', '--directory', agent['cwd'], 'claude', 'attach', agent['sessionId'].split('-')[0]],
                         start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {'opened': True}
    # Activate the terminal containing this process; do not start a competing session.
    with tempfile.TemporaryDirectory(prefix='serpantinum-agent-focus-') as tmp:
        target = Path(tmp) / 'focus.js'
        marker = 'serpantinum-agent-' + str(os.getpid())
        target.write_text('const ids = ' + json.dumps(agent['ancestors']) + ';\n'
            'const w = workspace.windowList().find(w => ids.includes(w.pid));\n'
            'if (w) { w.minimized = false; workspace.currentDesktop = w.desktops[0] || workspace.currentDesktop; workspace.activeWindow = w; }')
        def dbus(*args):
            return subprocess.run(['qdbus6', 'org.kde.KWin', '/Scripting', *args], capture_output=True, text=True, check=True, timeout=5)
        try:
            dbus('org.kde.kwin.Scripting.loadScript', str(target), marker)
            dbus('org.kde.kwin.Scripting.start')
        finally:
            dbus('org.kde.kwin.Scripting.unloadScript', marker)
    return {'opened': True}


if __name__ == '__main__':
    try:
        provider = sys.argv[1]
        if not barsettings.provider(provider):
            raise ValueError('Unknown provider')
        if len(sys.argv) > 2 and sys.argv[2] == 'native':
            native_chat(provider)
        if len(sys.argv) > 2 and sys.argv[2] == 'embed':
            attach_embedded(provider, int(sys.argv[3]))
        print(json.dumps(open_agent(provider, int(sys.argv[3])) if len(sys.argv) > 2 and sys.argv[2] == 'open'
                         else {'agents': agents(provider)}, ensure_ascii=False))
    except Exception as e:
        print(json.dumps({'error': str(e)}, ensure_ascii=False))
