const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const code = fs.readFileSync(require('node:path').join(__dirname, '../package/contents/code/spotify-lyrics.js'), 'utf8');

async function runCase(req, current, get) {
    const calls = [];
    const posted = [];
    let events;
    const context = {
        window: {}, URLSearchParams, AbortSignal,
        setTimeout(callback, ms) {
            return 1; // API timeout callbacks stay inert in the mock
        },
        EventSource: class { constructor(url) { assert.equal(url, 'http://127.0.0.1:19736/events'); events = this; } },
        Spicetify: {Player: {data: {item: current}}, CosmosAsync: {get: async url => { calls.push(url); return get(url); }}},
        fetch: async (url, options) => {
            assert.match(url, /^http:\/\/127\.0\.0\.1:19736\//);
            assert.equal(options?.headers?.Authorization, undefined);
            if (url.endsWith('/pending')) return {ok: true, json: async () => ({requests: [req]})};
            posted.push(JSON.parse(options.body));
            return {ok: true};
        },
    };
    context.window.Spicetify = context.Spicetify;
    await vm.runInNewContext(code, context);
    await events.onmessage({data: JSON.stringify({requests: [req]})});
    assert.equal(posted.length, 1);
    return {calls, result: posted[0]};
}

(async () => {
    const id = 'a'.repeat(22);
    const req = {key: 'key', title: 'Song', artist: 'Artist', album: 'Album', duration: '180', trackId: id};
    const payload = {lyrics: {syncType: 'LINE_SYNCED', lines: [{startTimeMs: '1000', words: 'test'}]}};
    let test = await runCase(req, undefined, () => payload);
    assert.equal(test.calls.length, 1);
    assert.match(test.calls[0], new RegExp('color-lyrics/v2/track/' + id));
    assert.equal(test.result.status, 'ok');
    assert.equal(test.result.trackId, id);
    test = await runCase({...req, trackId: ''}, {uri: 'spotify:track:' + id, metadata: {title: 'Song', artist_name: 'Artist'}}, () => payload);
    assert.equal(test.calls.length, 1); // uses current URI, never performs a fuzzy title search
    for (const status of [401, 403, 404, 500]) {
        test = await runCase(req, undefined, () => { throw {status}; });
        assert.equal(test.result.status, status === 404 ? 'none' : 'error');
        if (status === 401 || status === 403) assert.equal(test.result.error, 'auth');
    }
    test = await runCase({...req, trackId: ''}, undefined, url => url.includes('/search?') ? {tracks: {items: [
        {id: 'b'.repeat(22), name: 'Different song', artists: [{name: 'Artist'}], duration_ms: 180000},
        {id, name: 'Song', artists: [{name: 'Artist'}], album: {name: 'Album'}, duration_ms: 180000},
    ]}} : payload);
    assert.equal(test.result.trackId, id);
    console.log('Spotify extension: exact IDs, current URI, search validation, auth/404/network errors, and no loopback credentials passed.');
})();
