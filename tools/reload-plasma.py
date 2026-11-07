#!/usr/bin/env python3
"""Reload only the shell process; preserve applications launched from its panels."""
from pathlib import Path
import os
import subprocess as sp

def output(*args):return sp.check_output(list(args),text=True).strip()
unit='plasma-plasmashell.service'
if sp.run(['systemctl','--user','is-active','--quiet',unit]).returncode:
    sp.run(['kquitapp6','plasmashell'],check=True)
    sp.Popen(['kstart','plasmashell'],start_new_session=True,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
else:
    runtime=Path(os.environ.get('XDG_RUNTIME_DIR','/run/user/'+str(os.getuid())))
    override=runtime/'systemd/user'/ (unit+'.d')/'zz-vibebar-reload.conf'
    if override.exists():raise SystemExit('Reload override already exists')
    original=output('systemctl','--user','show',unit,'-p','KillMode','--value')
    override.parent.mkdir(parents=True,exist_ok=True)
    try:
        override.write_text('[Service]\nKillMode=process\n')
        sp.run(['systemctl','--user','daemon-reload'],check=True)
        assert output('systemctl','--user','show',unit,'-p','KillMode','--value')=='process'
        sp.run(['systemctl','--user','restart',unit],check=True)
    finally:
        override.unlink(missing_ok=True)
        sp.run(['systemctl','--user','daemon-reload'],check=True)
    assert output('systemctl','--user','show',unit,'-p','KillMode','--value')==original
print('Plasma panel reloaded; application processes preserved.')
