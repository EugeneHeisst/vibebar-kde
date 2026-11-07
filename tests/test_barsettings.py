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
    def test_disabled_provider_cannot_be_launched(self):
        c=barsettings.load();c['aiProviders'][0]['enabled']=False;barsettings.save(c)
        self.assertIsNone(barsettings.provider('codex'))

if __name__=='__main__':unittest.main()
