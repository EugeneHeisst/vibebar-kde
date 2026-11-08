#!/usr/bin/env python3
"""Shared, validated per-user Vibebar preferences. No credentials are stored here."""
import copy
import json
import os
from pathlib import Path
import re
import shlex
import tempfile

PATH = Path(os.environ.get('VIBEBAR_CONFIG_HOME', Path(os.environ.get('XDG_CONFIG_HOME', Path.home()/'.config'))/'vibebar-kde'))/'settings.json'
PRESETS = [
    dict(key='codex', label='Codex', command='codex', desktopEntry='chatgpt', desktopCommand='chatgpt', enabled=True),
    dict(key='opencode', label='OpenCode', command='opencode', desktopEntry='ai.opencode.desktop', desktopCommand='opencode-desktop', enabled=True),
    dict(key='claude', label='Claude', command='claude', desktopEntry='', desktopCommand='', enabled=True),
    dict(key='gemini', label='Gemini CLI', command='gemini', desktopEntry='', desktopCommand='', enabled=True),
]
DEFAULT = dict(version=1, appearance=dict(font='Iosevka Nerd Font', scale=1.0, radius=10, background='#1e1f25', accent='#aaaaac', timeFormat='HH:mm:ss', centerGap=12),
               modules={k:True for k in ('music','ai','timer','weather','tray','workspaces')},
               players=[dict(id='spotify',label='Spotify',match='spotify',command='spotify',enabled=True)], aiProviders=PRESETS[:2])

def validate(data):
    if not isinstance(data,dict): raise ValueError('Настройки должны быть объектом')
    result=copy.deepcopy(DEFAULT)
    a=data.get('appearance',{})
    for key in ('font','timeFormat'):
        if key in a:
            value=str(a[key]).strip()
            if not value or len(value)>100: raise ValueError('Пустой или слишком длинный '+key)
            result['appearance'][key]=value
    for key,lo,hi in [('scale',.75,1.5),('radius',0,24),('centerGap',0,200)]:
        if key in a:
            value=float(a[key])
            if not lo<=value<=hi:raise ValueError('Недопустимый '+key)
            result['appearance'][key]=value
    for key in ('background','accent'):
        if key in a:
            if not re.fullmatch(r'#[0-9a-fA-F]{6}',str(a[key])):raise ValueError('Цвет: #RRGGBB')
            result['appearance'][key]=a[key]
    for key in result['modules']:
        if key in data.get('modules',{}):result['modules'][key]=bool(data['modules'][key])
    for group,ident in [('players','id'),('aiProviders','key')]:
        if group not in data:continue
        if not isinstance(data[group],list) or len(data[group])>30:raise ValueError('Слишком много записей')
        result[group]=[];seen=set()
        for item in data[group]:
            if not isinstance(item,dict):raise ValueError('Неверная запись')
            key=str(item.get(ident,''))
            if not re.fullmatch(r'[a-z][a-z0-9_-]{0,47}',key) or key in seen:raise ValueError('Идентификаторы должны быть уникальными: '+key)
            seen.add(key)
            record={ident:key,'label':str(item.get('label',key)).strip()[:80],'enabled':bool(item.get('enabled',True))}
            if not record['label']:raise ValueError('Укажите название')
            command=str(item.get('command','')).strip()
            if len(command)>2000 or '\x00' in command:raise ValueError('Неверная команда')
            if command:shlex.split(command)  # execute argv, never a shell command
            if group=='aiProviders' and not command:raise ValueError('Укажите команду CLI')
            record['command']=command
            if group=='players':
                record['match']=str(item.get('match',key)).strip().lower()[:160]
                if not record['match']:raise ValueError('Укажите идентификатор MPRIS')
            else:
                for k in ('desktopEntry','desktopCommand'):record[k]=str(item.get(k,''))[:2000]
                if record['desktopCommand']:shlex.split(record['desktopCommand'])
            result[group].append(record)
    return result

def load():
    try:return validate(json.loads(PATH.read_text()))
    except FileNotFoundError:return copy.deepcopy(DEFAULT)

def save(data):
    result=validate(data);PATH.parent.mkdir(parents=True,exist_ok=True)
    fd,tmp=tempfile.mkstemp(prefix='.settings-',dir=PATH.parent)
    try:
        with os.fdopen(fd,'w') as f:json.dump(result,f,ensure_ascii=False,indent=2);f.write('\n')
        os.replace(tmp,PATH)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)
    return result

def provider(key):
    return next((p for p in load()['aiProviders'] if p['key']==key and p['enabled']),None)

if __name__=='__main__':
    import sys
    try:
        action=sys.argv[1] if len(sys.argv)>1 else 'get'
        if action=='launch-player':
            import subprocess
            p=next((p for p in load()['players'] if p['id']==sys.argv[2] and p['enabled']),None)
            if not p or not p['command']:raise ValueError('Команда запуска не задана')
            subprocess.Popen(shlex.split(p['command']),stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
            result={'started':True}
        else:result=save(json.loads(sys.argv[2])) if action=='set' else load()
        print(json.dumps(result,ensure_ascii=False))
    except Exception as e:
        print(json.dumps({'error':str(e)},ensure_ascii=False));sys.exit(1)
