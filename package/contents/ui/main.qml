import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.mpris as Mpris
import org.kde.plasma.private.volume as Vol
import org.kde.plasma.workspace.keyboardlayout as KeyboardLayouts
import org.kde.taskmanager as TaskManager
import org.kde.kirigami as Kirigami
import "../code/CommandCallbacks.js" as CommandCallbacks

PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea
    preferredRepresentation: fullRepresentation

    function g(cp) { return String.fromCodePoint(cp); }

    // --------------------------------------------------------------- popouts
    // One popout at a time. A click on the pill that just closed its popout (focus loss
    // happens on press, before the click) must not reopen it immediately.
    property string openPopup: ""
    property string lastClosed: ""
    property double lastClosedAt: 0
    function popupClosed(n) {
        if (openPopup !== n) return;
        openPopup = "";
        lastClosed = n;
        lastClosedAt = Date.now();
    }
    // Pinned popouts stay up on focus loss and when another popout opens; a click on
    // their pill (or Esc / the pin button) unpins and closes them.
    property var pinnedPopups: ({})
    function isPinned(n) { return pinnedPopups[n] === true; }
    function setPinned(n, on) {
        const p = Object.assign({}, pinnedPopups);
        if (on) p[n] = true; else delete p[n];
        pinnedPopups = p;
    }
    function shown(n) { return openPopup === n || isPinned(n); }
    function togglePopup(n) {
        if (isPinned(n)) { setPinned(n, false); popupClosed(n); return; }
        if (openPopup === n) { popupClosed(n); return; }
        if (lastClosed === n && Date.now() - lastClosedAt < 350) return;
        openPopup = n;
    }

    // Shared across screens; machine-specific preferences never live in the package.
    property var preferences: {"version": 1, "appearance": {"font": "Iosevka Nerd Font", "scale": 1.0, "radius": 10, "background": "#1e1f25", "accent": "#aaaaac", "timeFormat": "HH:mm:ss"}, "modules": {"music": true, "ai": true, "timer": true, "weather": true, "tray": true, "workspaces": true}, "players": [{"id": "spotify", "label": "Spotify", "match": "spotify", "command": "spotify", "enabled": true}], "aiProviders": [{"key": "codex", "label": "Codex", "command": "codex", "desktopEntry": "chatgpt", "desktopCommand": "chatgpt", "enabled": true}, {"key": "opencode", "label": "OpenCode", "command": "opencode", "desktopEntry": "ai.opencode.desktop", "desktopCommand": "opencode-desktop", "enabled": true}]}
    property string preferencesJson: ""
    property bool preferencesBusy: false
    property string preferencesError: ""
    signal preferencesSaved()
    readonly property string preferencesPy: decodeURIComponent(Qt.resolvedUrl("../code/barsettings.py").toString().replace("file://", ""))
    readonly property var musicPlayers: preferences.players.filter(p => p.enabled)
    readonly property var aiProviders: preferences.aiProviders.filter(p => p.enabled)
    function moduleEnabled(key) { return preferences.modules[key] !== false; }
    function applyAppearance() {
        const a = preferences.appearance;
        pal.font = a.font; pal.radius = a.radius; pal.barBg = a.background; pal.mauve = a.accent; timeFormat = a.timeFormat;
    }
    function acceptPreferences(value) {
        const oldProviders = JSON.stringify(aiProviders);
        preferences = value; applyAppearance(); pickPlayer();
        if (oldProviders !== JSON.stringify(aiProviders)) refreshAi();
    }
    function loadPreferences() {
        if (preferencesBusy) return;
        run("python3 " + shq(preferencesPy) + " get", out => {
            if (out === preferencesJson) return;
            try { const r = JSON.parse(out); if (r.error) return; preferencesJson = out; acceptPreferences(r); } catch(e) {}
        });
    }
    function savePreferences(value) {
        if (preferencesBusy) return;
        preferencesBusy = true; preferencesError = "";
        run("python3 " + shq(preferencesPy) + " set " + shq(JSON.stringify(value)), (out, code) => {
            preferencesBusy = false;
            try { const r = JSON.parse(out); if (code || r.error) { preferencesError = r.error || "Не удалось сохранить"; return; }
                preferencesJson = out; acceptPreferences(r); preferencesSaved();
            } catch(e) { preferencesError = "Не удалось сохранить настройки"; }
        });
    }
    function openBarSettings() { popupClosed("system"); settingsWindow.open(); }
    SettingsWindow { id: settingsWindow; ctl: root; th: pal }
    function launchMusic(id) {
        run("python3 " + shq(preferencesPy) + " launch-player " + shq(id));
    }
    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.loadPreferences() }

    // ---------------------------------------------------------------- theme
    // Defaults = Serpantinum matugen palette; refreshed from qs_colors.json.
    QtObject {
        id: pal
        property string font: "Iosevka Nerd Font"
        property int radius: 10
        property color barBg: "#1e1f25"   // bar background (fixed, not from matugen)
        property color base: "#0d0e13"
        property color mantle: "#1a1b21"
        property color text: "#e3e2e9"
        property color subtext0: "#d4d5dd"
        property color subtext1: "#b4b5bf"
        property color surface0: "#1e1f25"
        property color surface1: "#292a2f"
        property color surface2: "#34343a"
        property color mauve: "#aaaaac"   // accent (fixed, not from matugen)
        property color red: "#ffb4ab"
        property color peach: "#e2bbdb"
        // Iosevka is narrow, so small sizes are hard to read: text ×1.3,
        // icons (16–23) ×1.1, big numbers as is (9→12, 12→16, 14→18, 18→20).
        function px(n) { return Math.round((n >= 24 ? n : n * (n < 16 ? 1.3 : 1.1)) * root.preferences.appearance.scale); }
    }

    // ------------------------------------------------------- shell commands
    P5Support.DataSource {
        id: sh
        engine: "executable"
        connectedSources: []
        property var cbs: CommandCallbacks.create()
        onNewData: (source, data) => {
            const cb = CommandCallbacks.take(cbs, source);
            disconnectSource(source);
            if (cb) cb(data["stdout"] || "", data["exit code"]);
        }
    }
    function run(cmd, cb) {
        if (!CommandCallbacks.begin(sh.cbs, cmd, cb)) return; // already running
        sh.connectSource(cmd);
    }

    readonly property string colorsCmd: "cat \"$HOME/.local/state/serpantinum/qs_colors.json\" 2>/dev/null"
    readonly property string settingsCmd: "jq -c '{theme: .theme.borderRadius, loc: .general.location, fmt: .bar.time.format}' \"$HOME/.config/serpantinum/settings.json\" 2>/dev/null"

    function loadColors() {
        run(colorsCmd, out => {
            try {
                const c = JSON.parse(out);
                for (const k of ["base", "mantle", "text", "subtext0", "subtext1", "surface0", "surface1", "surface2", "red", "peach"])
                    if (c[k]) pal[k] = c[k];
                // matugen's secondary text is too dim on the bar background
                if (c.subtext0) pal.subtext0 = Qt.lighter(c.subtext0, 1.08);
                if (c.subtext1) pal.subtext1 = Qt.lighter(c.subtext1, 1.25);
            } catch (e) {}
        });
    }

    property real lat: 55.75
    property real lon: 37.62
    property string timeFormat: "HH:mm:ss"
    function loadSettings() {
        run(settingsCmd, out => {
            try {
                const s = JSON.parse(out);
                if (s.theme !== null && s.theme !== undefined) pal.radius = s.theme;
                if (s.loc && s.loc.latitude !== undefined) { lat = s.loc.latitude; lon = s.loc.longitude; }
                if (s.fmt) timeFormat = s.fmt;
            } catch (e) {}
            applyAppearance();
            fetchWeather();
        });
    }

    Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.loadColors() }

    // ----------------------------------------------------- virtual desktops
    TaskManager.VirtualDesktopInfo { id: vdi }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: false
        filterByScreen: false
        filterByActivity: false
    }
    property var occupied: ({})
    function recomputeOccupied() {
        const occ = {};
        for (let i = 0; i < taskInst.count; i++) {
            const o = taskInst.objectAt(i);
            if (!o) continue;
            if (o.onAll) { for (const id of vdi.desktopIds) occ[id] = true; continue; }
            for (const id of (o.desks || [])) occ[id] = true;
        }
        occupied = occ;
    }
    Instantiator {
        id: taskInst
        model: tasks
        delegate: QtObject {
            required property var model
            property var desks: model.VirtualDesktops
            property bool onAll: model.IsOnAllVirtualDesktops
            onDesksChanged: Qt.callLater(root.recomputeOccupied)
            onOnAllChanged: Qt.callLater(root.recomputeOccupied)
        }
        onObjectAdded: Qt.callLater(root.recomputeOccupied)
        onObjectRemoved: Qt.callLater(root.recomputeOccupied)
    }
    function switchDesktop(n) {
        run("qdbus6 org.kde.KWin /KWin org.kde.KWin.setCurrentDesktop " + n);
    }

    // ---------------------------------------------------------------- media
    Mpris.Mpris2Model { id: mprisModel }
    // Only configured players belong here; row 0 is the automatic multiplexer.
    property string selectedPlayerId: ""
    property var autoPlayer: null
    readonly property var player: autoPlayer
    Instantiator {
        id: playerInst
        model: mprisModel
        delegate: QtObject {
            required property var model
            required property int index
            property var c: model.container
            property int status: c ? c.playbackStatus : 0
            property string track: c && c.track ? c.track : ""
            property string identity: c ? c.identity : ""
            property string desktopEntry: c ? c.desktopEntry : ""
            onStatusChanged: Qt.callLater(root.pickPlayer)
            onTrackChanged: Qt.callLater(root.pickPlayer)
            onIdentityChanged: Qt.callLater(root.pickPlayer)
            onDesktopEntryChanged: Qt.callLater(root.pickPlayer)
        }
        onObjectAdded: Qt.callLater(root.pickPlayer)
        onObjectRemoved: Qt.callLater(root.pickPlayer)
    }
    function pickPlayer() {
        let best = null, bestScore = -1;
        for (let i = 0; i < playerInst.count; i++) {
            const o = playerInst.objectAt(i);
            if (!o || o.index === 0 || !playerConfig(o.c)) continue;
            const configured = playerConfig(o.c);
            const score = (selectedPlayerId === configured.id ? 100 : 0) + (o.status === Mpris.PlaybackStatus.Playing ? 4 : 0)
                        + (o.track !== "" ? 2 : 0);
            if (score > bestScore) { best = o.c; bestScore = score; }
        }
        autoPlayer = best;
    }
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    // wheel over the media module = player volume (same as the slider in the music popout)
    function stepPlayerVolume(up) {
        if (!player) return;
        player.volume = Math.max(0, Math.min(1, Math.round((player.volume + (up ? 0.05 : -0.05)) * 100) / 100));
    }
    function titleOf(p) { return p && p.track ? p.track : ""; }
    function artistOf(p) { return p ? (p.artist || "") : ""; }
    // playerctld can mirror Spotify's identity and metadata, but is not Spotify itself.
    property int playerctldPid: -1
    Timer {
        interval: 30000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.run("pgrep -x playerctld | head -1", out => { root.playerctldPid = parseInt(out) || -1; Qt.callLater(root.pickPlayer); })
    }
    function playerConfig(p) {
        if (!p || (playerctldPid > 0 && p.instancePid === playerctldPid)) return null;
        const desktop = String(p.desktopEntry || "").toLowerCase(), identity = String(p.identity || "").toLowerCase();
        return musicPlayers.find(c => desktop === c.match || identity === c.match || identity.indexOf(c.match + " ") === 0
            || (c.match === "spotify" && desktop === "com.spotify.client")) || null;
    }
    function sourceOf(p) { const c = playerConfig(p); return c ? c.label : ""; }
    readonly property string trackTitle: (player && player.track) ? titleOf(player) : "Nothing is playing"

    // ------------------------------------------------------------- keyboard
    KeyboardLayouts.KeyboardLayout { id: kbl }
    readonly property string kbShort: {
        const l = kbl.layoutsList && kbl.layoutsList[kbl.layout];
        return l ? String(l.shortName).toUpperCase().substring(0, 2) : "--";
    }

    // --------------------------------------------------------------- volume
    Vol.SinkModel { id: sinkModel }
    // pulseaudio-qt exposes the default only as the per-row "Default" role
    property var sink: null
    Instantiator {
        id: sinkInst
        model: sinkModel
        delegate: QtObject {
            required property var model
            property bool isDefault: model.Default
            property var obj: model.PulseObject
            onIsDefaultChanged: Qt.callLater(root.updateDefaultSink)
        }
        onObjectAdded: Qt.callLater(root.updateDefaultSink)
        onObjectRemoved: Qt.callLater(root.updateDefaultSink)
    }
    function updateDefaultSink() {
        for (let i = 0; i < sinkInst.count; i++) {
            const o = sinkInst.objectAt(i);
            if (o && o.isDefault) { sink = o.obj; return; }
        }
        sink = null;
    }
    // "fifine  Microphone Analog Stereo" -> "fifine", "AD104 ... Digital Stereo (HDMI 3)" -> "HDMI"
    function shortSinkName(d) {
        if (!d) return "";
        if (/HDMI/i.test(d)) return "HDMI";
        if (/DisplayPort|\bDP\b/i.test(d)) return "DisplayPort";
        let n = d.replace(/\s*\(.*?\)\s*/g, " ")
                 .replace(/\b(Analog|Digital|Pro|Stereo|Mono|Surround\s*[\d.]*|Multichannel)\b/gi, "")
                 .replace(/\b(High Definition|Audio|Controller|Microphone|USB|Device|Output)\b/gi, "")
                 .replace(/\s+/g, " ").trim();
        return n || d;
    }
    readonly property int volume: sink ? Math.round(sink.volume / Vol.PulseAudio.NormalVolume * 100) : 0
    readonly property bool muted: !!sink && sink.muted
    function stepVolume(up) {
        if (!sink) return;
        const v = Math.max(0, Math.min(100, volume + (up ? 5 : -5)));
        sink.volume = Math.round(v / 100 * Vol.PulseAudio.NormalVolume);
    }

    // -------------------------------------------------------------- network
    property string netType: ""      // "wifi" | "ethernet" | ""
    property string netName: ""
    function refreshNet() {
        run("nmcli -t -f TYPE,STATE,CONNECTION device 2>/dev/null", out => {
            let type = "", name = "";
            for (const line of out.split("\n")) {
                const p = line.split(":");
                if (p.length < 3 || p[1] !== "connected") continue;
                if (p[0] === "wifi" || (p[0] === "ethernet" && type === "")) {
                    type = p[0]; name = p.slice(2).join(":");
                    if (type === "wifi") break;
                }
            }
            netType = type; netName = name;
        });
    }
    Timer { interval: 5000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshNet() }

    // ------------------------------------------------------------ bluetooth
    property bool btOn: false
    property string btDevice: ""
    function refreshBt() {
        run("timeout 3 bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && echo on || echo off; timeout 3 bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d' ' -f3-", out => {
            const lines = out.split("\n");
            btOn = lines[0] === "on";
            btDevice = btOn ? (lines[1] || "").trim() : "";
        });
    }
    Timer { interval: 5000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshBt() }

    // --------------------------------------------------------- cpu / memory
    property int cpu: 0
    property int mem: 0
    property var lastCpu: null
    function refreshSys() {
        run("head -n1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo", out => {
            const lines = out.split("\n");
            const v = lines[0].trim().split(/\s+/).slice(1).map(Number);
            const idle = v[3] + (v[4] || 0), total = v.reduce((a, b) => a + b, 0);
            if (lastCpu && total > lastCpu.total)
                cpu = Math.round(100 * (1 - (idle - lastCpu.idle) / (total - lastCpu.total)));
            lastCpu = { idle: idle, total: total };
            const mt = /MemTotal:\s*(\d+)/.exec(out), ma = /MemAvailable:\s*(\d+)/.exec(out);
            if (mt && ma) mem = Math.round(100 * (1 - ma[1] / mt[1]));
        });
    }
    Timer { interval: 2000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshSys() }

    // -------------------------------------------------------------- battery
    property int batLevel: -1
    property bool batCharging: false
    function refreshBat() {
        run("for b in /sys/class/power_supply/BAT*; do [ -e \"$b/capacity\" ] && cat \"$b/capacity\" \"$b/status\" && break; done", out => {
            const l = out.split("\n");
            batLevel = l[0] !== "" ? parseInt(l[0]) : -1;
            batCharging = l[1] === "Charging" || l[1] === "Full";
        });
    }
    Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshBat() }

    // -------------------------------------------------------------- weather
    property string temp: ""
    property int wcode: -1
    property bool isDay: true
    // open-meteo (same source as Serpantinum), wttr.in as fallback when it's unreachable
    function wwoToWmo(c) {
        if (c === 113) return 0;
        if (c === 116) return 2;
        if (c === 119 || c === 122) return 3;
        if (c === 143 || c === 248 || c === 260) return 45;
        if (c === 200 || (c >= 386 && c <= 395)) return 95;
        if ([179, 182, 185, 227, 230, 317, 320, 323, 326, 329, 332, 335, 338, 350, 362, 365, 368, 371, 374, 377].indexOf(c) !== -1) return 71;
        return 61;
    }
    function fetchWeather() {
        run("curl -sf -m 8 'https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon
            + "&current=temperature_2m,weather_code,is_day&timezone=auto' || curl -sf -m 20 'https://wttr.in/"
            + lat + "," + lon + "?format=j2'", out => {
            try {
                const j = JSON.parse(out);
                if (j.current) {
                    temp = Number(j.current.temperature_2m).toFixed(1) + "°C";
                    wcode = j.current.weather_code;
                    isDay = j.current.is_day === 1;
                } else {
                    const c = j.current_condition[0];
                    temp = Number(c.temp_C).toFixed(1) + "°C";
                    wcode = wwoToWmo(parseInt(c.weatherCode));
                    const h = new Date().getHours();
                    isDay = h >= 7 && h < 20;
                }
            } catch (e) {
                weatherRetry.restart();
            }
        });
    }
    Timer { interval: 15 * 60 * 1000; running: true; repeat: true; onTriggered: root.fetchWeather() }
    Timer { id: weatherRetry; interval: 2 * 60 * 1000; onTriggered: root.fetchWeather() }
    function weatherIcon(c) {
        if (c < 0) return g(0xF0590);
        if (c === 0) return isDay ? g(0xF0599) : g(0xF0594);
        if (c <= 2) return g(0xF0595);
        if (c === 3) return g(0xF0590);
        if (c <= 48) return g(0xF0591);                        // fog
        if (c === 65 || c === 82) return g(0xF0596);           // heavy rain
        if (c <= 67 || (c >= 80 && c <= 82)) return g(0xF0597); // drizzle / rain
        if (c <= 77 || c === 85 || c === 86) return g(0xF0598); // snow
        return g(0xF0593);                                     // thunderstorm
    }
    function weatherName(c) {
        if (c < 0) return "";
        if (c === 0) return "Clear";
        if (c <= 2) return "Partly cloudy";
        if (c === 3) return "Overcast";
        if (c <= 48) return "Fog";
        if (c <= 57) return "Drizzle";
        if (c <= 67 || (c >= 80 && c <= 82)) return "Rain";
        if (c <= 77 || c === 85 || c === 86) return "Snow";
        return "Thunderstorm";
    }

    // ----------------------------------------------------------------- tray
    // tray.py runs a StatusNotifierHost and keeps the items in $XDG_RUNTIME_DIR/serp-tray.json
    readonly property string trayPy: decodeURIComponent(Qt.resolvedUrl("../code/tray.py").toString().replace("file://", ""))
    function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    property string trayJson: ""
    property var trayItems: []
    function refreshTray() {
        run("cat \"$XDG_RUNTIME_DIR/serp-tray.json\" 2>/dev/null", out => {
            if (out === trayJson) return;
            trayJson = out;
            try { trayItems = JSON.parse(out).filter(i => i.status !== "Passive"); } catch (e) {}
        });
    }
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshTray() }
    Component.onCompleted: {
        loadSettings();
        // "[t]ray" keeps pgrep from matching this very shell command
        run("pgrep -f '[t]ray.py host' >/dev/null || setsid -f python3 " + shq(trayPy) + " host >/dev/null 2>&1");
    }
    function trayCall(verb, it, extra) {
        run("python3 " + shq(trayPy) + " " + verb + " " + shq(it.service) + " " + shq(it.path) + " " + extra);
    }

    // -------------------------------------------------------- KClock timer
    readonly property string timerPy: decodeURIComponent(Qt.resolvedUrl("../code/timerstatus.py").toString().replace("file://", ""))
    property var clockTimer: ({ running: false, text: "", label: "", count: 0, timers: [], alarms: [], alarmCount: 0, nextAlarm: null })
    property bool timerBusy: false
    property string timerError: ""
    function refreshClockTimer() {
        if (timerBusy) return;
        run("timeout 3 python3 " + shq(timerPy) + " 2>/dev/null", out => {
            try { clockTimer = JSON.parse(out); }
            catch (e) { clockTimer = { running: false, text: "", label: "", count: 0, timers: [], alarms: [], alarmCount: 0, nextAlarm: null }; }
        });
    }
    function timerAction(action, target) {
        if (timerBusy) return;
        timerBusy = true;
        timerError = "";
        run("timeout 4 python3 " + shq(timerPy) + " " + shq(action) + " " + shq(target) + " 2>/dev/null", (out, code) => {
            try {
                const result = JSON.parse(out);
                if (result.error) timerError = result.error;
                else clockTimer = result;
            } catch (e) { timerError = "Не удалось обновить часы"; }
            timerBusy = false;
        });
    }
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshClockTimer() }

    // ------------------------------------------------------ claude / codex
    // code/aistatus.py: account, plan limits and model for both CLIs ("/status" in the bar)
    readonly property string aiPy: decodeURIComponent(Qt.resolvedUrl("../code/aistatus.py").toString().replace("file://", ""))
    property var ai: ({})
    property bool aiBusy: false
    property bool aiRefreshPending: false
    function refreshAi() {
        if (aiBusy) { aiRefreshPending = true; return; }
        aiBusy = true; aiRefreshPending = false;
        run("python3 '" + aiPy + "' 2>/dev/null", out => {
            aiBusy = false;
            try { const r = JSON.parse(out); if (r && r.at) ai = r; } catch (e) {}
            if (aiRefreshPending) Qt.callLater(root.refreshAi);
        });
    }
    Timer { interval: 300000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refreshAi() }
    // opening the popout refreshes data older than a minute
    onOpenPopupChanged: if (openPopup === "ai" && (!ai.at || Date.now() / 1000 - ai.at > 60)) refreshAi()

    // ----------------------------------------------------------------- time
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    // ============================================================ the bar ==
    fullRepresentation: Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 600
        Layout.preferredHeight: 40
        color: pal.barBg

        // ------------------------------------------------------------ left
        SideGroup {
            objectName: "bar-left-modules"
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, centerPill.x - 6 - (root.preferences.appearance.centerGap ?? 12))
            height: parent.height
            spacing: 6

            // workspaces ("pills" face)
            Rectangle {
                visible: root.moduleEnabled("workspaces")
                height: 30
                width: wsRow.implicitWidth + 20
                radius: Math.max(0, pal.radius - 2)
                color: "transparent"
                Row {
                    id: wsRow
                    anchors.centerIn: parent
                    spacing: 8
                    Repeater {
                        model: vdi.desktopIds
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool current: modelData === vdi.currentDesktop
                            readonly property bool busy: !!root.occupied[modelData]
                            anchors.verticalCenter: parent.verticalCenter
                            height: 16
                            width: current ? 36 : 16
                            radius: 8
                            color: current ? pal.mauve : (wsMa.containsMouse ? pal.subtext1 : (busy ? pal.surface2 : pal.surface1))
                            border.width: busy && !current ? 1 : 0
                            border.color: pal.subtext1
                            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutQuint } }
                            Behavior on color { ColorAnimation { duration: 200 } }
                            MouseArea {
                                id: wsMa
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.switchDesktop(index + 1)
                            }
                        }
                    }
                }
                WheelHandler {
                    onWheel: ev => {
                        const ids = vdi.desktopIds, i = ids.indexOf(vdi.currentDesktop);
                        const n = ev.angleDelta.y > 0 ? Math.max(0, i - 1) : Math.min(ids.length - 1, i + 1);
                        if (n !== i) root.switchDesktop(n + 1);
                    }
                }
            }

            // media
            Row {
                visible: root.moduleEnabled("music")
                spacing: 4
                Pill {
                    id: mediaPill
                    th: pal
                    icon: root.g(0xF001)
                    text: root.trackTitle + (root.artistOf(root.player) ? " · " + root.artistOf(root.player) : "")
                    active: root.shown("music")   // lit only while its popout is open
                    maxTextWidth: 280
                    appearDelay: 80
                    onClicked: root.togglePopup("music")
                    onWheeled: wheel => root.stepPlayerVolume(wheel.angleDelta.y > 0)
                }
                Pill { th: pal; icon: root.g(0xF048); active: false; hPadding: 8; appearDelay: 120
                       onClicked: if (root.player) root.player.Previous()
                       onWheeled: wheel => root.stepPlayerVolume(wheel.angleDelta.y > 0) }
                Pill { th: pal; icon: root.playing ? root.g(0xF04C) : root.g(0xF04B); active: false; hPadding: 8; appearDelay: 160
                       onClicked: if (root.player) root.player.PlayPause()
                       onWheeled: wheel => root.stepPlayerVolume(wheel.angleDelta.y > 0) }
                Pill { th: pal; icon: root.g(0xF051); active: false; hPadding: 8; appearDelay: 200
                       onClicked: if (root.player) root.player.Next()
                       onWheeled: wheel => root.stepPlayerVolume(wheel.angleDelta.y > 0) }
            }
        }

        // ---------------------------------------------------------- center
        // clock + weather share one pill: clear while closed, accent-filled while the calendar is open
        Rectangle {
            id: centerPill
            objectName: "bar-clock"
            readonly property bool lit: root.shown("calendar")
            readonly property color fgMain: lit ? pal.base : pal.mauve
            readonly property color fgText: lit ? pal.base : pal.text
            readonly property color fgSub: lit ? pal.base : pal.subtext0
            anchors.centerIn: parent
            width: centerRow.implicitWidth + 28
            height: 34
            radius: Math.max(0, pal.radius - 2)
            color: lit ? (centerTap.pressed ? Qt.darker(pal.mauve, 1.28) : centerHover.hovered ? Qt.darker(pal.mauve, 1.14) : pal.mauve)
                       : (centerHover.hovered ? pal.surface1 : "transparent")
            Behavior on color { ColorAnimation { duration: 220 } }
            HoverHandler { id: centerHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: centerTap; onTapped: root.togglePopup("calendar") }

            Row {
                id: centerRow
                anchors.centerIn: parent
                spacing: 18

                Column {
                    id: clockCol
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: -2
                    Text {
                        text: Qt.formatTime(root.now, root.timeFormat)
                        font.family: pal.font
                        font.pixelSize: pal.px(14)
                        font.bold: true
                        color: centerPill.fgMain
                        Behavior on color { ColorAnimation { duration: 220 } }
                    }
                    Text {
                        text: Qt.formatDate(root.now, "dddd, MMMM d")
                        font.family: pal.font
                        font.pixelSize: pal.px(9)
                        color: centerPill.fgSub
                        Behavior on color { ColorAnimation { duration: 220 } }
                    }
                }

                Row {
                    visible: root.moduleEnabled("weather") && root.temp !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    IconText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.weatherIcon(root.wcode)
                        font.pixelSize: pal.px(18)
                        color: centerPill.fgText
                        Behavior on color { ColorAnimation { duration: 220 } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.temp
                        font.family: pal.font
                        font.pixelSize: pal.px(14)
                        color: centerPill.fgText
                        Behavior on color { ColorAnimation { duration: 220 } }
                    }
                }
            }
        }

        // ----------------------------------------------------------- right
        SideGroup {
            objectName: "bar-right-modules"
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - 6 - centerPill.x - centerPill.width - (root.preferences.appearance.centerGap ?? 12))
            height: parent.height
            alignRight: true
            spacing: 6

            Rectangle {
                id: trayPill
                // Drawer: collapsed to a chevron, slides open to the left on hover.
                // Stays open while a tray menu is shown; closes shortly after the mouse leaves.
                property bool open: false
                readonly property bool attention: root.trayItems.some(i => i.status === "NeedsAttention")
                readonly property int collapsedWidth: 30
                visible: root.moduleEnabled("tray") && root.trayItems.length > 0
                height: 30
                width: open ? trayRow.implicitWidth + chevron.width + 26 : collapsedWidth
                radius: Math.max(0, pal.radius - 2)
                color: trayHover.hovered ? Qt.darker(pal.surface1, 1.14) : pal.surface1
                clip: true
                Behavior on width { NumberAnimation { duration: 520; easing.type: Easing.OutQuint } }
                Behavior on color { ColorAnimation { duration: 180 } }

                HoverHandler {
                    id: trayHover
                    onHoveredChanged: {
                        if (hovered) { trayCloseTimer.stop(); trayOpenTimer.restart(); }
                        else { trayOpenTimer.stop(); trayCloseTimer.restart(); }
                    }
                }
                TapHandler { onTapped: trayPill.open = !trayPill.open }
                Timer { id: trayOpenTimer; interval: 90; onTriggered: trayPill.open = true }   // ignore fly-overs
                Timer {
                    id: trayCloseTimer
                    interval: 450
                    onTriggered: if (!trayHover.hovered && root.openPopup !== "traymenu") trayPill.open = false
                }
                Connections {
                    target: root
                    function onOpenPopupChanged() { if (root.openPopup !== "traymenu") trayCloseTimer.restart(); }
                }

                IconText {
                    id: chevron
                    anchors.right: parent.right
                    anchors.rightMargin: (trayPill.collapsedWidth - width) / 2
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.g(0xF0141)
                    font.pixelSize: pal.px(16)
                    color: trayPill.attention && !trayPill.open ? pal.red : pal.subtext0
                    rotation: trayPill.open ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: 420; easing.type: Easing.OutQuint } }
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                Row {
                    id: trayRow
                    anchors.right: chevron.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Repeater {
                        id: trayRep
                        model: root.trayItems
                        delegate: Item {
                            id: trayIcon
                            required property var modelData
                            required property int index
                            width: 18
                            height: 18
                            anchors.verticalCenter: parent.verticalCenter

                            // staggered reveal, right to left (nearest to the chevron first)
                            readonly property int revealDelay: (trayRep.count - 1 - index) * 35
                            opacity: trayPill.open ? 1 : 0
                            Behavior on opacity {
                                SequentialAnimation {
                                    PauseAnimation { duration: trayPill.open ? trayIcon.revealDelay : 0 }
                                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                                }
                            }
                            transform: Translate {
                                x: trayPill.open ? 0 : 14
                                Behavior on x {
                                    SequentialAnimation {
                                        PauseAnimation { duration: trayPill.open ? trayIcon.revealDelay : 0 }
                                        NumberAnimation { duration: 420; easing.type: Easing.OutQuint }
                                    }
                                }
                            }

                            Kirigami.Icon {
                                anchors.fill: parent
                                source: trayIcon.modelData.icon || trayIcon.modelData.pixmap
                                fallback: trayIcon.modelData.pixmap || "application-x-executable"
                                active: trayMa.containsMouse
                                scale: trayMa.pressed ? 0.85 : (trayMa.containsMouse ? 1.12 : 1)
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            }
                            Rectangle {   // NeedsAttention dot
                                visible: trayIcon.modelData.status === "NeedsAttention"
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: -2
                                width: 6; height: 6; radius: 3
                                color: pal.red
                            }
                            PlasmaCore.ToolTipArea {
                                anchors.fill: parent
                                active: trayPill.open
                                mainText: trayIcon.modelData.tooltip || trayIcon.modelData.title || trayIcon.modelData.id
                                subText: trayIcon.modelData.tooltipSub
                                textFormat: Text.StyledText
                            }
                            MouseArea {
                                id: trayMa
                                enabled: trayPill.open
                                anchors.fill: parent
                                anchors.margins: -5
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                function openMenu() {
                                    const it = trayIcon.modelData;
                                    if (!it.menu) { root.trayCall("contextmenu", it, "0 0"); return; }
                                    trayMenu.trayItem = it;
                                    trayMenu.visualParent = trayIcon;
                                    root.togglePopup("traymenu");
                                }
                                onClicked: mouse => {
                                    const it = trayIcon.modelData;
                                    if (mouse.button === Qt.RightButton) openMenu();
                                    else if (mouse.button === Qt.MiddleButton) root.trayCall("secondary", it, "0 0");
                                    else if (it.itemIsMenu) openMenu();
                                    else root.run("python3 " + root.shq(root.trayPy) + " activate " + root.shq(it.service) + " " + root.shq(it.path) + " 0 0",
                                                  (out, code) => { if (code === 2) openMenu(); });
                                }
                                onWheel: wheel => root.trayCall("scroll", trayIcon.modelData, String(wheel.angleDelta.y))
                            }
                        }
                    }
                }
            }

            Pill {
                visible: root.moduleEnabled("timer")
                id: timerPill
                th: pal
                icon: root.g(!root.clockTimer.running && root.clockTimer.alarmCount > 0 ? 0xF0020 : 0xF0150)
                text: root.clockTimer.running ? root.clockTimer.text : root.clockTimer.nextAlarm ? root.clockTimer.nextAlarm.time : ""
                active: root.shown("timer")
                appearDelay: 100
                onClicked: { root.timerAction("activate", ""); root.togglePopup("timer"); }
                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: root.clockTimer.running ? (root.clockTimer.label || "Таймер") + " · " + root.clockTimer.text : root.clockTimer.nextAlarm ? "Будильник · " + root.clockTimer.nextAlarm.time : "Таймер и будильник"
                    subText: "Таймеры: " + root.clockTimer.count + " · будильники: " + (root.clockTimer.alarmCount || 0)
                }
            }
            AiPill {
                visible: root.moduleEnabled("ai")
                id: aiPill
                th: pal
                ctl: root
                popup: aiPopup
                appearDelay: 120
            }
            Pill {
                th: pal
                icon: root.g(0xF030C)
                text: root.kbShort
                active: false
                appearDelay: 140
                onClicked: kbl.switchToNextLayout()
            }
            Pill {
                th: pal
                icon: root.muted || root.volume === 0 ? root.g(0xF0581)
                      : root.volume < 34 ? root.g(0xF057F) : root.volume < 67 ? root.g(0xF0580) : root.g(0xF057E)
                text: (root.muted ? "Muted" : root.volume + "%") + (root.sink ? "  ·  " + root.shortSinkName(root.sink.description) : "")
                maxTextWidth: 240
                id: volPill
                active: root.shown("volume")   // lit only while its popout is open
                appearDelay: 180
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) { if (root.sink) root.sink.muted = !root.sink.muted; }
                    else root.togglePopup("volume");
                }
                onWheeled: wheel => root.stepVolume(wheel.angleDelta.y > 0)
            }
            ConnPill {
                id: netPill
                th: pal
                ctl: root
                popup: netPopup
                appearDelay: 220
            }
            Pill {
                th: pal
                icon: root.g(0xF4BC)
                text: root.cpu + "%  " + root.g(0xF035B) + " " + root.mem + "%"
                active: false
                id: sysPill
                appearDelay: 260
                onClicked: { sysPopup.visualParent = sysPill; root.togglePopup("system"); }
            }
            Pill {
                th: pal
                visible: root.batLevel >= 0
                icon: root.batCharging ? root.g(0xF0084) : root.g(0xF0079)
                text: root.batLevel + "%"
                active: root.batLevel > 20 || root.batCharging
                id: batPill
                accent: active ? pal.peach : pal.red
                appearDelay: 300
                onClicked: { sysPopup.visualParent = batPill; root.togglePopup("system"); }
            }
        }

        // --------------------------------------------------------- popouts
        MusicPopup { ctl: root; th: pal; visualParent: mediaPill; player: root.player }
        CalendarPopup {
            ctl: root; th: pal; visualParent: centerPill
            now: root.now
            timeFormat: root.timeFormat
            weatherIcon: root.weatherIcon(root.wcode)
            weatherTemp: root.temp
            weatherText: root.weatherName(root.wcode)
        }
        VolumePopup { ctl: root; th: pal; visualParent: volPill; sinks: sinkModel; sink: root.sink }
        TrayMenuPopup { id: trayMenu; ctl: root; th: pal; visualParent: trayPill; trayPy: root.trayPy }
        TimerPopup { ctl: root; th: pal; visualParent: timerPill }
        AiPopup { id: aiPopup; ctl: root; th: pal; visualParent: aiPill; ai: root.ai; busy: root.aiBusy; onRefreshRequested: root.refreshAi() }
        NetworkPopup { id: netPopup; ctl: root; th: pal; visualParent: netPill }
        SystemPopup {
            id: sysPopup; ctl: root; th: pal; visualParent: sysPill
            cpu: root.cpu; mem: root.mem
            batLevel: root.batLevel; batCharging: root.batCharging
        }
    }
}
