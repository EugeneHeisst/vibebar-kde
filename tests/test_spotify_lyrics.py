import importlib.util
import json
from pathlib import Path
import tempfile
import threading
import time
import unittest
from urllib.error import HTTPError
from urllib.request import Request, urlopen

spec = importlib.util.spec_from_file_location('lyrics', Path(__file__).parents[1] / 'package/contents/code/lyrics.py')
lyrics = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lyrics)


class SpotifyLyricsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        lyrics.CACHE = Path(cls.tmp.name)
        cls.server = lyrics.ThreadingHTTPServer(('127.0.0.1', 0), lyrics.Bridge)
        lyrics.PORT = cls.server.server_port
        lyrics.BASE = f'http://127.0.0.1:{lyrics.PORT}'
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.tmp.cleanup()

    def test_sync_and_unsynced(self):
        result = lyrics.parse_spotify({'lyrics': {'syncType': 'LINE_SYNCED', 'provider': 'Musixmatch', 'lines': [
            {'startTimeMs': '2230', 'words': 'second'}, {'startTimeMs': '1000', 'words': 'first'}]}})
        self.assertEqual(result['synced'], [[1.0, 'first'], [2.23, 'second']])
        self.assertEqual(result['provider'], 'Musixmatch')
        plain = lyrics.parse_spotify({'lyrics': {'syncType': 'UNSYNCED', 'lines': [{'startTimeMs': '0', 'words': 'plain'}]}})
        self.assertEqual(plain['synced'], [])
        self.assertEqual(plain['plain'], 'plain')
        self.assertEqual(lyrics.parse_spotify({})['state'], 'none')

    def exchange(self, title, response):
        output = []
        worker = threading.Thread(target=lambda: output.append(lyrics.api('/lookup', {'artist': 'artist', 'title': title}, 21)))
        worker.start()
        pending = []
        for _ in range(100):
            pending = lyrics.api('/pending')['requests']
            if pending:
                break
            time.sleep(.02)
        self.assertTrue(pending)
        req = pending[0]
        lyrics.api('/result', dict(response, key=req['key']))
        worker.join(3)
        self.assertFalse(worker.is_alive())
        self.assertEqual(lyrics.api('/pending')['requests'], [])
        return req, output[0]

    def test_bridge_returns_and_caches_spotify_lines(self):
        req, result = self.exchange('cached song', {'status': 'ok', 'trackId': 'a' * 22, 'payload': {
            'lyrics': {'syncType': 'LINE_SYNCED', 'lines': [{'startTimeMs': '3210', 'words': 'test line'}]}}})
        self.assertEqual(result['synced'], [[3.21, 'test line']])
        self.assertEqual(result['source'], 'spotify')
        self.assertEqual(lyrics.read_cache(req['key']), result)
        self.assertEqual(lyrics.api('/lookup', {'artist': 'artist', 'title': 'cached song'}), result)
        self.assertEqual(lyrics.api('/pending')['requests'], [])

    def test_errors_are_not_cached(self):
        req, result = self.exchange('auth failure', {'status': 'error', 'error': 'auth'})
        self.assertEqual(result['state'], 'error')
        self.assertIsNone(lyrics.read_cache(req['key']))

    def test_missing_lyrics_cached_and_stale_cache_expires(self):
        req, result = self.exchange('missing lyrics', {'status': 'none'})
        self.assertEqual(result['state'], 'none')
        path = lyrics.CACHE / (req['key'] + '.json')
        data = json.loads(path.read_text())
        data['saved'] -= 3601
        path.write_text(json.dumps(data))
        self.assertIsNone(lyrics.read_cache(req['key']))

    def test_event_stream_pushes_requests_without_browser_polling(self):
        stream = urlopen(Request(lyrics.BASE + '/events', headers={'Origin': 'https://xpui.app.spotify.com'}), timeout=3)
        self.assertEqual(stream.headers['Content-Type'], 'text/event-stream')
        self.assertEqual(stream.headers['Access-Control-Allow-Origin'], 'https://xpui.app.spotify.com')
        output = []
        worker = threading.Thread(target=lambda: output.append(lyrics.api('/lookup', {'artist': 'artist', 'title': 'SSE song'}, 21)))
        worker.start()
        req = None
        for _ in range(12):
            line = stream.readline().decode().strip()
            if line.startswith('data: '):
                requests = json.loads(line[6:])['requests']
                if requests:
                    req = requests[0]
                    break
        self.assertIsNotNone(req)
        lyrics.api('/result', {'key': req['key'], 'status': 'none'})
        worker.join(3)
        self.assertEqual(output[0]['state'], 'none')
        stream.close()

    def test_cors_blocks_unrelated_websites(self):
        for origin, status in [('https://example.com', 403), ('null', 403), ('https://xpui.app.spotify.com', 200)]:
            req = Request(lyrics.BASE + '/pending', headers={'Origin': origin})
            try:
                with urlopen(req) as response:
                    self.assertEqual(response.status, status)
                    self.assertEqual(response.headers['Access-Control-Allow-Origin'], origin)
            except HTTPError as error:
                self.assertEqual(error.code, status)
                error.close()


if __name__ == '__main__':
    unittest.main()
