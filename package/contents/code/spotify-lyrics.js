// Spotify lyrics in the authenticated desktop session; no exported tokens/cookies.
(async function serpantinumLyrics() {
    if (window.__serpantinumLyrics) return;
    window.__serpantinumLyrics = true;
    const bridge = "http://127.0.0.1:19736";
    const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
    const normalize = text => String(text || "").normalize("NFKC").toLocaleLowerCase().replace(/\s+/g, " ").trim();
    const spotifyId = uri => /^(?:spotify:track:|https:\/\/open\.spotify\.com\/track\/)([a-zA-Z0-9]{22})(?:[?/#]|$)/.exec(uri || "")?.[1];
    const bounded = promise => Promise.race([promise, wait(12000).then(() => { throw new Error("timeout"); })]);

    async function findTrack(req) {
        if (/^[a-zA-Z0-9]{22}$/.test(req.trackId)) return req.trackId;
        const current = Spicetify.Player.data?.item || Spicetify.Player.origin?._state?.item;
        const meta = current?.metadata || {};
        if (normalize(meta.title) === normalize(req.title)
            && (!req.artist || normalize(meta.artist_name) === normalize(req.artist))) {
            const id = spotifyId(current.uri);
            if (id) return id;
        }
        const q = new URLSearchParams({q: `track:${req.title} artist:${req.artist}`, type: "track", limit: "10"});
        const result = await bounded(Spicetify.CosmosAsync.get("https://api.spotify.com/v1/search?" + q));
        const tracks = result.tracks?.items || [];
        const candidates = tracks.filter(track => normalize(track.name) === normalize(req.title)
            && (!req.artist || track.artists?.some(artist => normalize(artist.name) === normalize(req.artist)))
            && (!Number(req.duration) || Math.abs(track.duration_ms / 1000 - Number(req.duration)) <= 8));
        candidates.sort((a, b) => (normalize(b.album?.name) === normalize(req.album)) - (normalize(a.album?.name) === normalize(req.album))
            || Math.abs(a.duration_ms / 1000 - Number(req.duration)) - Math.abs(b.duration_ms / 1000 - Number(req.duration)));
        return candidates[0]?.id;
    }

    async function lookup(req) {
        let trackId = "";
        try {
            trackId = await findTrack(req);
            if (!trackId) return {key: req.key, status: "none"};
            const payload = await bounded(Spicetify.CosmosAsync.get(
                `https://spclient.wg.spotify.com/color-lyrics/v2/track/${trackId}?format=json&vocalRemoval=false&market=from_token`));
            if (!payload?.lyrics) throw new Error("response");
            return {key: req.key, trackId, status: "ok", payload: {lyrics: payload.lyrics}};
        } catch (error) {
            const status = Number(error?.status || error?.code || error?.response?.status);
            return {key: req.key, trackId, status: status === 404 ? "none" : "error",
                error: status === 401 || status === 403 ? "auth" : "spotify"};
        }
    }

    if (!window.Spicetify?.CosmosAsync || !Spicetify.Player) {
        await new Promise(resolve => Spicetify.Events.platformLoaded.on(resolve));
    }
    const completed = new Map();
    const active = new Set();
    // EventSource dispatches network events even with Spotify hidden in the tray.
    // It reconnects automatically after the bridge/Plasma restarts.
    const events = new EventSource(bridge + "/events");
    window.__serpantinumLyricsEvents = events;
    events.onmessage = async event => {
        let requests;
        try { requests = JSON.parse(event.data).requests || []; } catch (_) { return; }
        for (const req of requests) {
            if (active.has(req.key)) continue;
            active.add(req.key);
            try {
                const cached = completed.get(req.key);
                const result = cached && Date.now() - cached.saved < 60000 ? cached.result : await lookup(req);
                if (result.status !== "error") completed.set(req.key, {result, saved: Date.now()});
                if (completed.size > 32) completed.delete(completed.keys().next().value);
                // CosmosAsync adds session headers; use fetch for loopback.
                await fetch(bridge + "/result", {method: "POST", body: JSON.stringify(result),
                    headers: {"Content-Type": "text/plain"}, signal: AbortSignal.timeout(5000)});
            } catch (_) { /* bridge may restart while a Spotify request is pending */ }
            finally {
                active.delete(req.key);
            }
        }
    };
})();
