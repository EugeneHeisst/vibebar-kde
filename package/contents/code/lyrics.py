#!/usr/bin/env python3
"""Spotify lyrics through Spicetify. No account credentials leave Spotify.

lyrics.py <artist> <title> <album> <seconds> [player]
lyrics.py --serve / --ensure
"""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib import request

PORT = 19736
BASE = f"http://127.0.0.1:{PORT}"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "serpantinum/lyrics-spotify"
ORIGINS = {"https://xpui.app.spotify.com", "https://zlink.spa.spotify.com", "https://open.spotify.com"}
PENDING = {}
LOCK = threading.Lock()
CHANGED = threading.Condition(LOCK)
REVISION = 0


def api(path, body=None, timeout=2):
    data = None if body is None else json.dumps(body).encode()
    req = request.Request(BASE + path, data=data, headers={"Content-Type": "application/json"})
    with request.urlopen(req, timeout=timeout) as response:
        return json.load(response)


def ensure_bridge():
    try:
        return api("/health").get("service") == "serpantinum-spotify-lyrics"
    except (OSError, ValueError):
        subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--serve"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    for _ in range(20):
        time.sleep(.1)
        try:
            return api("/health").get("service") == "serpantinum-spotify-lyrics"
        except (OSError, ValueError):
            pass
    return False


def track_id(artist, title, player):
    """Get the exact Spotify ID only while MPRIS metadata matches this request."""
    if player and "spotify" not in player.lower():
        return ""
    try:
        import dbus
        obj = dbus.SessionBus().get_object("org.mpris.MediaPlayer2.spotify", "/org/mpris/MediaPlayer2")
        meta = obj.Get("org.mpris.MediaPlayer2.Player", "Metadata",
                       dbus_interface="org.freedesktop.DBus.Properties", timeout=2)
        if str(meta.get("xesam:title", "")) != title:
            return ""
        if artist and artist.casefold() != ", ".join(meta.get("xesam:artist", [])).casefold():
            return ""
        match = re.search(r"(?:spotify:track:|open\.spotify\.com/track/)([A-Za-z0-9]{22})", str(meta.get("xesam:url", "")))
        return match[1] if match else ""
    except Exception:
        return ""


def parse_spotify(payload):
    lyrics = payload.get("lyrics", {})
    synced, plain = [], []
    for line in lyrics.get("lines", []):
        words = str(line.get("words", ""))
        plain.append(words)
        if lyrics.get("syncType") in ("LINE_SYNCED", "WORD_SYNCED"):
            try:
                stamp = float(line["startTimeMs"]) / 1000
                if 0 <= stamp < 86400:
                    synced.append([stamp, words])
            except (KeyError, TypeError, ValueError):
                pass
    synced.sort(key=lambda line: line[0])
    return {"source": "spotify", "synced": synced, "plain": "\n".join(plain),
            "provider": lyrics.get("providerDisplayName") or lyrics.get("provider", ""),
            "state": "ok" if synced or any(plain) else "none"}


def read_cache(key):
    try:
        data = json.loads((CACHE / (key + ".json")).read_text())
        ttl = 604800 if data["result"].get("state") == "ok" else 3600
        if time.time() - data["saved"] < ttl:
            return data["result"]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def write_cache(key, result):
    if result.get("state") not in ("ok", "none"):
        return
    CACHE.mkdir(parents=True, exist_ok=True, mode=0o700)
    temp = CACHE / (key + ".tmp")
    temp.write_text(json.dumps({"saved": time.time(), "result": result}, ensure_ascii=False))
    temp.chmod(0o600)
    temp.replace(CACHE / (key + ".json"))


class Bridge(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def allowed(self):
        origin = self.headers.get("Origin")
        return self.headers.get("Host") == f"127.0.0.1:{PORT}" and (not origin or origin in ORIGINS)

    def reply(self, body, status=200):
        data = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        if self.headers.get("Origin") in ORIGINS:
            self.send_header("Access-Control-Allow-Origin", self.headers["Origin"])
            self.send_header("Vary", "Origin")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
            self.send_header("Access-Control-Allow-Private-Network", "true")
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_OPTIONS(self):
        self.reply({}, 200 if self.allowed() else 403)

    def do_GET(self):
        if not self.allowed():
            return self.reply({}, 403)
        if self.path == "/health":
            return self.reply({"service": "serpantinum-spotify-lyrics"})
        if self.path == "/pending":
            with LOCK:
                pending = [entry["request"] for entry in PENDING.values()]
            return self.reply({"requests": pending})
        if self.path == "/events":
            return self.events()
        self.reply({}, 404)

    def events(self):
        # Network events keep working while Spotify is in the tray; browser timers
        # are throttled there and cannot reliably poll for requests.
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        if self.headers.get("Origin") in ORIGINS:
            self.send_header("Access-Control-Allow-Origin", self.headers["Origin"])
            self.send_header("Vary", "Origin")
        self.end_headers()
        seen = -1
        try:
            self.wfile.write(b"retry: 1000\n\n")
            self.wfile.flush()
            while True:
                with CHANGED:
                    if REVISION == seen:
                        CHANGED.wait(15)
                    data = {"requests": [entry["request"] for entry in PENDING.values()]} if REVISION != seen else None
                    seen = REVISION
                message = "data: " + json.dumps(data) + "\n\n" if data is not None else ": heartbeat\n\n"
                self.wfile.write(message.encode())
                self.wfile.flush()
        except (OSError, ConnectionError):
            pass

    def do_POST(self):
        if not self.allowed():
            return self.reply({}, 403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 262144:
                return self.reply({}, 413)
            body = json.loads(self.rfile.read(size))
            if not isinstance(body, dict):
                raise ValueError()
        except (ValueError, TypeError):
            return self.reply({}, 400)
        if self.path == "/lookup":
            return self.lookup(body)
        if self.path == "/result":
            return self.result(body)
        self.reply({}, 404)

    def lookup(self, body):
        global REVISION
        fields = [str(body.get(field, ""))[:512] for field in ("artist", "title", "album", "duration", "trackId")]
        if not fields[1]:
            return self.reply({"source": "spotify", "state": "none"})
        key = hashlib.sha256("\0".join(fields).encode()).hexdigest()
        cached = read_cache(key)
        if cached is not None:
            return self.reply(cached)
        with LOCK:
            entry = PENDING.get(key)
            if entry is None:
                if len(PENDING) >= 16:
                    return self.reply({"state": "error", "error": "busy"})
                entry = {"request": dict(zip(("artist", "title", "album", "duration", "trackId"), fields), key=key),
                         "event": threading.Event(), "result": None}
                PENDING[key] = entry
                REVISION += 1
                CHANGED.notify_all()
        entry["event"].wait(18)
        with LOCK:
            PENDING.pop(key, None)
            result = entry["result"]
        self.reply(result or {"source": "spotify", "state": "error", "error": "offline"})

    def result(self, body):
        key = body.get("key")
        with LOCK:
            entry = PENDING.get(key) if isinstance(key, str) else None
            if not entry or entry["event"].is_set():
                return self.reply({}, 404)
            status = body.get("status")
            if status == "ok":
                try:
                    result = parse_spotify(body.get("payload", {}))
                except (TypeError, AttributeError, ValueError):
                    return self.reply({}, 400)
            elif status == "none":
                result = {"source": "spotify", "state": "none"}
            else:
                result = {"source": "spotify", "state": "error", "error": str(body.get("error", "spotify"))[:40]}
            result["trackId"] = str(body.get("trackId", ""))[:22]
            try:
                write_cache(key, result)
            except OSError:
                pass
            entry["result"] = result
            entry["event"].set()
        self.reply({"ok": True})


def lrclib(artist, title, duration):
    """Open lyrics database, for tracks the Spotify lookup can't find (Volna, browsers)."""
    from urllib import parse
    headers = {"User-Agent": "serpantinum-kde-bar (https://github.com/EugeneHeisst)"}

    def get(url):
        with request.urlopen(request.Request(url, headers=headers), timeout=8) as response:
            return json.load(response)

    hit = None
    try:
        query = {"artist_name": artist, "track_name": title}
        if duration and duration != "0":
            query["duration"] = duration
        hit = get("https://lrclib.net/api/get?" + parse.urlencode(query))
    except Exception:
        try:
            found = get("https://lrclib.net/api/search?" + parse.urlencode({"q": f"{artist} {title}".strip()}))
            hit = next((h for h in found if h.get("syncedLyrics")), found[0] if found else None)
        except Exception:
            return None
    if not hit:
        return None
    synced = []
    for line in (hit.get("syncedLyrics") or "").splitlines():
        match = re.match(r"\[(\d+):(\d+(?:\.\d+)?)\](.*)", line)
        if match:
            synced.append([int(match[1]) * 60 + float(match[2]), match[3].strip()])
    plain = hit.get("plainLyrics") or "\n".join(s for _, s in synced)
    if not synced and not plain:
        return None
    return {"source": "lrclib", "synced": synced, "plain": plain, "provider": "LRCLIB", "state": "ok"}


def main():
    if sys.argv[1:] == ["--serve"]:
        try:
            ThreadingHTTPServer(("127.0.0.1", PORT), Bridge).serve_forever()
        except OSError:
            pass
        return
    if sys.argv[1:] == ["--ensure"]:
        ensure_bridge()
        return
    if len(sys.argv) < 5:
        print("{}")
        return
    artist, title, album, duration = sys.argv[1:5]
    player = sys.argv[5] if len(sys.argv) > 5 else ""
    body = dict(artist=artist, title=title, album=album, duration=duration,
                trackId=track_id(artist, title, player))
    try:
        if not ensure_bridge():
            raise OSError()
        result = api("/lookup", body, timeout=21)
    except (OSError, ValueError):
        result = {"source": "spotify", "state": "error", "error": "offline"}
    if result.get("state") != "ok":
        key = "lrclib-" + hashlib.sha1(f"{artist}\u0001{title}\u0001{duration}".encode()).hexdigest()
        result = read_cache(key) or result
        if result.get("source") != "lrclib":
            found = lrclib(artist, title, duration)
            if found:
                write_cache(key, found)
                result = found
    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
