#!/usr/bin/env python3
"""Album art for players that don't send any (Volna in Chromium): Deezer search, then iTunes.

cover.py <artist> <title>  ->  prints the image URL, or nothing
"""
import json
import os
from pathlib import Path
import sys
import time
from urllib import parse, request

CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "serpantinum/covers.json"
HEADERS = {"User-Agent": "serpantinum-kde-bar (https://github.com/EugeneHeisst)"}


def fetch(url):
    with request.urlopen(request.Request(url, headers=HEADERS), timeout=6) as response:
        return json.load(response)


def deezer(artist, title):
    q = f'artist:"{artist}" track:"{title}"' if artist else title
    data = fetch("https://api.deezer.com/search?" + parse.urlencode({"q": q, "limit": 1})).get("data") or []
    return data[0]["album"].get("cover_xl") or data[0]["album"].get("cover_big") if data else ""


def itunes(artist, title):
    data = fetch("https://itunes.apple.com/search?" + parse.urlencode({"term": f"{artist} {title}", "entity": "song", "limit": 1}))
    results = data.get("results") or []
    return results[0].get("artworkUrl100", "").replace("100x100bb", "600x600bb") if results else ""


def main():
    if len(sys.argv) < 3 or not sys.argv[2].strip():
        return
    artist, title = sys.argv[1].strip(), sys.argv[2].strip()
    key = f"{artist}\u0001{title}".casefold()
    try:
        cache = json.loads(CACHE.read_text())
    except (OSError, ValueError):
        cache = {}
    hit = cache.get(key)
    # a miss is retried after a day, a found cover is kept for a month
    if hit and time.time() - hit["saved"] < (2592000 if hit["url"] else 86400):
        print(hit["url"])
        return
    url = ""
    for source in (deezer, itunes):
        try:
            url = source(artist, title)
        except (OSError, ValueError, KeyError, IndexError, TypeError):
            url = ""
        if url:
            break
    cache[key] = {"url": url, "saved": time.time()}
    CACHE.parent.mkdir(parents=True, exist_ok=True)
    temp = CACHE.with_suffix(".tmp")
    temp.write_text(json.dumps(dict(list(cache.items())[-500:]), ensure_ascii=False))
    temp.replace(CACHE)
    print(url)


if __name__ == "__main__":
    main()
