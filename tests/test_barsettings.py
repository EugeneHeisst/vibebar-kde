import copy
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'package/contents/code'))
import barsettings
import aisessions

class SettingsTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.path=Path(self.tmp.name)/'settings.json'
        self.patch=patch.object(barsettings,'PATH',self.path);self.patch.start()
    def tearDown(self):self.patch.stop();self.tmp.cleanup()
    def test_defaults_keep_spotify_only(self):
        c=barsettings.load();self.assertEqual([p['match'] for p in c['players']],['spotify'])
        self.assertFalse(self.path.exists())
    def test_clock_gap_defaults_and_persists_without_losing_preferences(self):
        c=barsettings.load();self.assertEqual(c['appearance']['centerGap'],12)
        c['appearance']['centerGap']=28
        saved=barsettings.save(c);self.assertEqual(barsettings.load(),saved)
        self.assertEqual(saved['appearance']['centerGap'],28)
        c['appearance']['centerGap']=0
        self.assertEqual(barsettings.save(c)['appearance']['centerGap'],0)
        del c['appearance']['centerGap']
        self.assertEqual(barsettings.validate(c)['appearance']['centerGap'],12)
    def test_invalid_clock_gap_keeps_previous_file(self):
        c=barsettings.save(barsettings.load());before=self.path.read_bytes()
        for bad in [-1,201,float('inf'),float('nan'),'invalid']:
            with self.subTest(value=bad):
                c['appearance']['centerGap']=bad
                with self.assertRaises(ValueError):barsettings.save(c)
                self.assertEqual(self.path.read_bytes(),before)
    def test_add_remove_disable_and_reload(self):
        c=barsettings.load();c['players'].append(dict(id='vlc',label='VLC',match='vlc',command='vlc',enabled=True))
        c['players'][0]['enabled']=False;c['aiProviders']=[dict(key='local',label='Local AI',command='python3 -i',enabled=True)]
        c['appearance']['accent']='#812348';c['modules']['weather']=False
        saved=barsettings.save(c);self.assertEqual(barsettings.load(),saved)
        self.assertFalse(barsettings.provider('codex'));self.assertEqual(barsettings.provider('local')['command'],'python3 -i')
        c['players']=[];c['aiProviders']=[];barsettings.save(c)
        self.assertEqual(barsettings.load()['players'],[]);self.assertEqual(barsettings.load()['aiProviders'],[])
    def test_invalid_save_keeps_previous_file(self):
        c=barsettings.save(barsettings.load());before=self.path.read_bytes()
        for bad in ['#xyz','red','#12345']:
            c['appearance']['accent']=bad
            with self.assertRaises(ValueError):barsettings.save(c)
            self.assertEqual(self.path.read_bytes(),before)
    def test_duplicate_and_invalid_provider_ids_rejected(self):
        c=barsettings.load();c['aiProviders']*=2
        with self.assertRaises(ValueError):barsettings.save(c)
        c=barsettings.load();c['aiProviders'][0]['key']='bad;echo'
        with self.assertRaises(ValueError):barsettings.save(c)
    def test_custom_executable_uses_argv_not_shell(self):
        c=barsettings.load();c['aiProviders']=[dict(key='custom',label='Custom',command='python3 -i "path with spaces.py"',enabled=True)]
        barsettings.save(c);self.assertEqual(aisessions.provider_executable('custom'),__import__('shutil').which('python3'))
    def test_user_cli_is_found_without_login_shell_path(self):
        c=barsettings.load();c['aiProviders']=[dict(key='custom',label='User CLI',command='my-ai',enabled=True)]
        barsettings.save(c)
        binary=Path(self.tmp.name)/'.npm-global/bin/my-ai';binary.parent.mkdir(parents=True);binary.write_text('#!/bin/sh\n');binary.chmod(0o755)
        with patch.object(aisessions.Path,'home',return_value=Path(self.tmp.name)),patch.object(aisessions.shutil,'which',return_value=None):
            self.assertEqual(aisessions.provider_executable('custom'),str(binary))
    def test_custom_native_cli_uses_configured_argv_and_home(self):
        c=barsettings.load();c['aiProviders']=[dict(key='custom',label='Custom',command='python3 -i "file with spaces.py"',enabled=True)]
        barsettings.save(c);calls=[]
        def run(args,**kwargs):
            calls.append(args)
            return __import__('subprocess').CompletedProcess(args,1 if 'has-session' in args else 0)
        with patch.object(aisessions.Path,'home',return_value=Path(self.tmp.name)),patch.object(aisessions.subprocess,'run',side_effect=run),patch.object(aisessions.os,'execvpe',side_effect=RuntimeError('attached')):
            with self.assertRaisesRegex(RuntimeError,'attached'):aisessions.native_chat('custom')
        launched=next(a for a in calls if 'new-session' in a)
        argv=__import__('shlex').split(launched[-1])
        self.assertEqual(argv[1:],['-i','file with spaces.py'])
        self.assertEqual(launched[launched.index('-c')+1],self.tmp.name)
        self.assertTrue(any('set-environment' in a and '.npm-global/bin' in a[-1] for a in calls))
    def test_disabled_provider_cannot_be_launched(self):
        c=barsettings.load();c['aiProviders'][0]['enabled']=False;barsettings.save(c)
        self.assertIsNone(barsettings.provider('codex'))

if __name__=='__main__':unittest.main()
