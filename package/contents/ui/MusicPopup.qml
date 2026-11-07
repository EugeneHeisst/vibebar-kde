import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris

Popup {
    id: pop
    name: "music"
    contentWidth: 440

    property var player: null          // chosen by the bar (ctl.player)
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property real progress: player && player.length > 0 ? Math.min(1, player.position / player.length) : 0

    function g(cp) { return String.fromCodePoint(cp); }
    // Spotify sometimes reports open.spotify.com/image/<id>, which isn't an image URL
    // Missing album art can be looked up by artist and title.
    property string extCover: ""
    readonly property string coverPy: decodeURIComponent(Qt.resolvedUrl("../code/cover.py").toString().replace("file://", ""))
    readonly property string artSource: {
        const u = player && player.artUrl ? String(player.artUrl) : extCover;
        return u.replace("https://open.spotify.com/image/", "https://i.scdn.co/image/");
    }
    function fmt(us) {
        if (!(us > 0)) return "--:--";
        const s = Math.floor(us / 1000000), m = Math.floor(s / 60);
        return (m < 10 ? "0" : "") + m + ":" + (s % 60 < 10 ? "0" : "") + (s % 60);
    }

    Timer {
        interval: 1000
        repeat: true
        running: pop.visible && pop.playing
        onTriggered: if (pop.player) pop.player.updatePosition()
    }
    onVisibleChanged: {
        if (!visible) return;
        if (player) player.updatePosition();
        // Spotify closed -> start it in the background, without a window (code/spotify-bg.sh)
        // (its window grabs focus while starting: keep the popout open meanwhile)
        if (!ctl.musicPlayers.some(p => p.id === "spotify" || p.match === "spotify")) return;
        keepOpen = true;
        ctl.run(shq(spotifyBg) + " >/dev/null 2>&1; echo done", () => { keepOpen = false; });
        if (trackKey && lyricsState === "error") lyricsDelay.restart();
    }
    readonly property string spotifyBg: decodeURIComponent(Qt.resolvedUrl("../code/spotify-bg.sh").toString().replace("file://", ""))

    // ------------------------------------------------------------ lyrics (Spotify)
    // code/lyrics.py prints {synced: [[sec, line]…], plain, source: "spotify", state}.
    readonly property string lyricsPy: decodeURIComponent(Qt.resolvedUrl("../code/lyrics.py").toString().replace("file://", ""))
    property bool showLyrics: true
    property var lyricLines: []         // [{t: seconds or -1, s: text}]
    property bool lyricsSynced: false
    property string lyricsState: "none" // loading | ok | none | error
    property string lyricsError: ""
    property int curLine: -1
    readonly property string trackKey: player && player.track
        ? [ctl.artistOf(player), ctl.titleOf(player), (player.album || ""), Math.round((player.length || 0) / 1e6),
           (player.desktopEntry || player.identity || "")].join("\u0001") : ""
    onTrackKeyChanged: {
        lyricLines = []; curLine = -1; lyricsState = trackKey ? "loading" : "none"; lyricsDelay.restart();
        extCover = "";
        if (trackKey && player && !player.artUrl) {
            const key = trackKey;
            ctl.run("python3 " + shq(coverPy) + " " + shq(ctl.artistOf(player)) + " " + shq(ctl.titleOf(player)), out => {
                if (key === pop.trackKey) pop.extCover = String(out).trim();
            });
        }
    }
    property string lyricsSource: "spotify"

    // "open Spotify" button: focus its window, or (no window, e.g. hidden in the tray) run
    // `spotify`, which shows the already running instance or starts it
    readonly property string raisePy: decodeURIComponent(Qt.resolvedUrl("../code/raise.sh").toString().replace("file://", ""))
    function openSpotify() {
        const configured = ctl.playerConfig(player) || ctl.musicPlayers[0];
        if (!configured) { ctl.openBarSettings(); return; }
        const entry = player ? String(player.desktopEntry || "") : configured.match;
        ctl.run(shq(raisePy) + " 0 " + shq(entry) + " >/dev/null 2>&1", (out, code) => { if (code) ctl.launchMusic(configured.id); });
        ctl.popupClosed(name);
    }

    function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    Timer {                                 // debounce: metadata arrives in pieces on track change
        id: lyricsDelay
        interval: 400
        onTriggered: {
            const key = pop.trackKey;
            if (!key) return;
            pop.lyricsState = "loading";
            pop.fetchLyrics(key);
        }
    }
    function fetchLyrics(key) {
            const p = key.split("\u0001");
            pop.ctl.run("python3 " + pop.shq(pop.lyricsPy) + " " + p.map(pop.shq).join(" "), out => {
                if (key !== pop.trackKey) return;   // track changed meanwhile
                let r = {};
                try { r = JSON.parse(out) || {}; } catch (e) {}
                if (r.synced && r.synced.length) {
                    pop.lyricLines = r.synced.map(x => ({ t: x[0], s: x[1] }));
                    pop.lyricsSynced = true;
                } else if (r.plain) {
                    pop.lyricLines = r.plain.split("\n").map(s => ({ t: -1, s: s }));
                    pop.lyricsSynced = false;
                }
                pop.lyricsError = r.error || "";
                pop.lyricsSource = r.source || "spotify";
                pop.lyricsState = pop.lyricLines.length ? "ok" : (r.state === "error" ? "error" : "none");
                pop.syncLine();
            });
    }

    Timer {
        interval: 10000
        running: pop.visible && pop.lyricsState === "error"
        repeat: true
        onTriggered: lyricsDelay.restart()
    }

    // MPRIS position is only polled once a second; interpolate between polls
    property real posBase: 0            // µs
    property real posStamp: 0           // ms (Date.now) when posBase was read
    Connections {
        target: pop.player
        function onPositionChanged() { pop.posBase = pop.player.position; pop.posStamp = Date.now(); }
    }
    function nowSec() {
        if (!player) return 0;
        return (posBase + (playing ? (Date.now() - posStamp) * 1000 : 0)) / 1e6;
    }
    function syncLine() {
        if (!lyricsSynced || !lyricLines.length) { curLine = -1; return; }
        const t = nowSec() + 0.25;      // show a line a hair early, like Spotify does
        let lo = 0, hi = lyricLines.length - 1, idx = -1;
        while (lo <= hi) {
            const mid = (lo + hi) >> 1;
            if (lyricLines[mid].t <= t) { idx = mid; lo = mid + 1; } else hi = mid - 1;
        }
        // MPRIS polls jitter by a few hundred ms; don't bounce back to the previous line
        if (idx === curLine - 1 && curLine >= 0 && t > lyricLines[curLine].t - 0.8) return;
        if (idx !== curLine) curLine = idx;
    }
    Timer {
        interval: 100
        repeat: true
        running: pop.visible && pop.showLyrics && pop.lyricsSynced && pop.playing
        onTriggered: pop.syncLine()
    }
    onPosBaseChanged: syncLine()

    component CtlButton: Rectangle {
        id: b
        property string icon: ""
        property bool big: false
        property bool on: false
        signal clicked()
        width: big ? 46 : 34
        height: width
        radius: big ? pop.th.radius + 2 : Math.max(0, pop.th.radius - 2)
        readonly property color bgc: big || on ? pop.th.mauve : pop.th.surface1
        color: bMa.pressed ? Qt.darker(bgc, 1.28) : (bMa.containsMouse ? Qt.darker(bgc, 1.14) : bgc)
        Behavior on color { ColorAnimation { duration: 180 } }
        Text {
            anchors.centerIn: parent
            text: b.icon
            font.family: pop.th.font
            font.pixelSize: pop.th.px(b.big ? 20 : 14)
            color: b.big || b.on ? pop.th.base : pop.th.subtext0
        }
        MouseArea { id: bMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
    }

    ColumnLayout {
        width: parent.width
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 18

            // ------------------------------- vinyl record with the album art label
            Item {
                id: deck
                Layout.preferredWidth: 176
                Layout.preferredHeight: 160
                readonly property real d: 156          // record diameter

                // spinning part: record + grooves + album-art label
                Item {
                    id: disc
                    width: deck.d
                    height: deck.d
                    anchors.verticalCenter: parent.verticalCenter

                    NumberAnimation on rotation {
                        from: 0; to: 360
                        duration: 6000            // ~ 10 rpm, calm enough to watch
                        loops: Animation.Infinite
                        running: true
                        paused: !(pop.visible && pop.playing)
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "#0c0c0e"
                        border.width: 1
                        border.color: Qt.alpha(pop.th.mauve, 0.35)
                    }
                    Repeater {                    // grooves
                        model: 9
                        delegate: Rectangle {
                            required property int index
                            anchors.centerIn: parent
                            width: deck.d - 10 - index * 6
                            height: width
                            radius: width / 2
                            color: "transparent"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, index % 3 === 0 ? 0.07 : 0.035)
                        }
                    }

                    // label: album art (Spotify / any MPRIS artUrl) or an accent disc
                    Rectangle {
                        anchors.centerIn: parent
                        width: deck.d * 0.64
                        height: width
                        radius: width / 2
                        color: pop.th.mauve
                        Text {
                            anchors.centerIn: parent
                            visible: labelArt.status !== Image.Ready
                            text: pop.g(0xF075A)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(26)
                            color: pop.th.base
                        }
                    }
                    Kirigami.ShadowedImage {
                        id: labelArt
                        anchors.centerIn: parent
                        width: deck.d * 0.64
                        height: width
                        radius: width / 2
                        color: "transparent"
                        source: pop.artSource
                        sourceSize: Qt.size(320, 320)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 350 } }
                    }
                    Rectangle {                   // spindle hole
                        anchors.centerIn: parent
                        width: 12; height: 12; radius: 6
                        color: pop.th.barBg
                        border.width: 2
                        border.color: Qt.rgba(0, 0, 0, 0.5)
                    }
                    Rectangle {                   // off-centre dot so the spin is visible
                        x: parent.width / 2 - 3
                        y: parent.height * 0.5 - deck.d * 0.32 + 7
                        width: 6; height: 6; radius: 3
                        color: Qt.rgba(1, 1, 1, 0.55)
                        visible: labelArt.status !== Image.Ready
                    }
                }

                // static light reflection over the spinning record
                Shape {
                    anchors.fill: disc
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: 0
                        strokeColor: "transparent"
                        fillGradient: ConicalGradient {
                            centerX: deck.d / 2; centerY: deck.d / 2
                            angle: 45
                            GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 0.10) }
                            GradientStop { position: 0.08; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 0.42; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 0.50; color: Qt.rgba(1, 1, 1, 0.08) }
                            GradientStop { position: 0.58; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 0.92; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 1.00; color: Qt.rgba(1, 1, 1, 0.10) }
                        }
                        PathAngleArc {
                            centerX: deck.d / 2; centerY: deck.d / 2
                            radiusX: deck.d / 2 - 1; radiusY: deck.d / 2 - 1
                            startAngle: 0; sweepAngle: 360
                        }
                    }
                }

                // tonearm: rests on the record while playing, lifts off when paused
                Item {
                    id: arm
                    x: deck.width - 22
                    y: 8
                    width: 16; height: 16
                    rotation: pop.playing ? 24 : 0
                    transformOrigin: Item.Center
                    Behavior on rotation { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
                    z: 2

                    Rectangle {                   // arm tube
                        x: parent.width / 2 - 2
                        y: parent.height / 2
                        width: 4; height: 92
                        radius: 2
                        color: pop.th.subtext1
                    }
                    Rectangle {                   // headshell
                        x: parent.width / 2 - 6
                        y: parent.height / 2 + 88
                        width: 12; height: 18
                        radius: 3
                        color: pop.th.mauve
                    }
                    Rectangle {                   // pivot
                        anchors.fill: parent
                        radius: width / 2
                        color: pop.th.surface2
                        border.width: 2
                        border.color: pop.th.subtext1
                    }
                }
            }

            // ------------------------------------------------------ track info
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    Layout.rightMargin: 26          // room for the "open Spotify" button
                    text: pop.player && pop.player.track ? pop.ctl.titleOf(pop.player) : "Nothing is playing"
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(17)
                    font.bold: true
                    color: pop.th.text
                }
                Text {
                    Layout.fillWidth: true
                    text: "By " + (pop.ctl.artistOf(pop.player) || "Unknown artist")
                    elide: Text.ElideRight
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(12)
                    color: pop.th.subtext0
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            pop.player && pop.player.album ? pop.g(0xF0025) + " " + pop.player.album : "",
                            "Via " + (pop.player ? pop.ctl.sourceOf(pop.player) : "Offline")
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            visible: modelData !== ""
                            height: 22
                            width: Math.min(chipTxt.implicitWidth + 16, 230)
                            radius: 6
                            color: pop.th.surface1
                            Text {
                                id: chipTxt
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, 214)
                                elide: Text.ElideRight
                                text: modelData
                                font.family: pop.th.font
                                font.pixelSize: pop.th.px(10)
                                font.bold: true
                                color: pop.th.subtext0
                            }
                        }
                    }
                }

                SSlider {
                    th: pop.th
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    implicitHeight: 10
                    value: pop.progress
                    onMoved: v => { if (pop.player && pop.player.canSeek && pop.player.length > 0) pop.player.position = v * pop.player.length; }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: pop.fmt(pop.player ? pop.player.position : 0); font.family: pop.th.font; font.pixelSize: pop.th.px(10); color: pop.th.mauve }
                    Item { Layout.fillWidth: true }
                    Text { text: pop.fmt(pop.player ? pop.player.length : 0); font.family: pop.th.font; font.pixelSize: pop.th.px(10); color: pop.th.mauve }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: pop.ctl.musicPlayers.length > 1
            spacing: 6
            Repeater {
                model: pop.ctl.musicPlayers
                delegate: Rectangle {
                    required property var modelData
                    width: choiceText.implicitWidth + 20; height: 28; radius: 7
                    color: pop.ctl.playerConfig(pop.player) && pop.ctl.playerConfig(pop.player).id === modelData.id ? pop.th.mauve : pop.th.surface1
                    Text { id: choiceText; anchors.centerIn: parent; text: modelData.label; font.family: pop.th.font; font.pixelSize: pop.th.px(11); color: parent.color === pop.th.mauve ? pop.th.base : pop.th.text }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { pop.ctl.selectedPlayerId = modelData.id; pop.ctl.pickPlayer(); if (!pop.player || !pop.ctl.playerConfig(pop.player) || pop.ctl.playerConfig(pop.player).id !== modelData.id) pop.ctl.launchMusic(modelData.id); } }
                }
            }
        }

        // ---------------------------------------------------------- controls
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 10
            CtlButton {
                icon: pop.g(0xF049D)
                // shuffle is a ShuffleStatus enum (Unknown/Off/On), not a bool
                on: !!pop.player && pop.player.shuffle === Mpris.ShuffleStatus.On
                onClicked: if (pop.player) pop.player.shuffle = pop.player.shuffle === Mpris.ShuffleStatus.On
                                                              ? Mpris.ShuffleStatus.Off : Mpris.ShuffleStatus.On
            }
            CtlButton { icon: pop.g(0xF048); onClicked: if (pop.player) pop.player.Previous() }
            CtlButton { big: true; icon: pop.playing ? pop.g(0xF04C) : pop.g(0xF04B); onClicked: if (pop.player) pop.player.PlayPause() }
            CtlButton { icon: pop.g(0xF051); onClicked: if (pop.player) pop.player.Next() }
            CtlButton {
                icon: pop.player && pop.player.loopStatus === Mpris.LoopStatus.Track ? pop.g(0xF0458) : pop.g(0xF0456)
                on: !!pop.player && (pop.player.loopStatus === Mpris.LoopStatus.Track || pop.player.loopStatus === Mpris.LoopStatus.Playlist)
                onClicked: {
                    if (!pop.player) return;
                    const l = pop.player.loopStatus;
                    pop.player.loopStatus = l === Mpris.LoopStatus.None ? Mpris.LoopStatus.Playlist
                                          : l === Mpris.LoopStatus.Playlist ? Mpris.LoopStatus.Track : Mpris.LoopStatus.None;
                }
            }
        }

        // ------------------------------------------------------ player volume
        RowLayout {
            visible: !!pop.player && !!pop.player.canControl
            Layout.fillWidth: true
            spacing: 10
            Text { text: pop.g(0xF057E); font.family: pop.th.font; font.pixelSize: pop.th.px(14); color: pop.th.subtext0 }
            SSlider {
                th: pop.th
                Layout.fillWidth: true
                implicitHeight: 10
                value: pop.player ? pop.player.volume : 0
                onMoved: v => { if (pop.player) pop.player.volume = v; }
            }
            Text {
                text: pop.player ? Math.round(pop.player.volume * 100) + "%" : ""
                font.family: pop.th.font
                font.pixelSize: pop.th.px(10)
                color: pop.th.subtext0
                Layout.preferredWidth: 30
                horizontalAlignment: Text.AlignRight
            }
        }

        // ------------------------------------------------------------ lyrics
        Rectangle {
            id: lyricsCard
            visible: !!pop.player && !!pop.player.track
            Layout.fillWidth: true
            implicitHeight: lyHead.height + (pop.showLyrics ? lyBody.height + 8 : 0) + 16
            radius: pop.th.radius
            color: pop.th.surface0
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

            // header: glyph + title + collapse chevron
            Item {
                id: lyHead
                x: 12; y: 8
                width: parent.width - 24
                height: 22
                // The whole header folds the lyrics panel.
                MouseArea { id: hdMa; z: 0; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pop.showLyrics = !pop.showLyrics }
                Row {
                    z: 1
                        anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text { text: pop.g(0xF036C); font.family: pop.th.font; font.pixelSize: pop.th.px(14); color: pop.th.mauve; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Lyrics · " + (pop.lyricsSource === "lrclib" ? "LRCLIB" : "Spotify") + (pop.lyricsState === "ok" && !pop.lyricsSynced ? " · unsynced" : "")
                        font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.bold: true
                        color: pop.th.subtext0
                    }
                }
            }

            Item {
                id: lyBody
                x: 6
                y: lyHead.y + lyHead.height + 4
                width: parent.width - 12
                height: pop.lyricsState === "ok" ? 168 : 40
                opacity: pop.showLyrics ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }

                Text {
                    anchors.centerIn: parent
                    visible: pop.lyricsState !== "ok"
                    text: pop.lyricsState === "loading" ? "Looking for lyrics…"
                        : pop.lyricsState === "error" ? (pop.lyricsError === "offline" ? "Waiting for Spotify…" : "Couldn't load Spotify lyrics")
                        : "No lyrics on Spotify"
                    font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.italic: true
                    color: pop.th.subtext0
                    opacity: 0.8
                }

                ListView {
                    id: lyList
                    anchors.fill: parent
                    visible: pop.lyricsState === "ok"
                    clip: true
                    model: pop.lyricLines
                    spacing: 2
                    // all delegates stay alive so the current line can always be located
                    cacheBuffer: 100000
                    // keep the current line in the middle; one eased scroll per line change
                    // (ListView's own highlight follow uses SmoothedAnimation and stutters)
                    function centerOn(i, animate) {
                        const it = i >= 0 ? itemAtIndex(i) : null;
                        if (!it) { if (i < 0) { scrollAnim.stop(); contentY = originY; } return; }
                        let y = it.y + it.height / 2 - height / 2;
                        y = Math.max(originY, Math.min(y, originY + contentHeight - height));
                        scrollAnim.stop();
                        if (!animate || !visible) { contentY = y; return; }
                        scrollAnim.from = contentY;
                        scrollAnim.to = y;
                        scrollAnim.start();
                    }
                    NumberAnimation on contentY {
                        id: scrollAnim
                        running: false
                        duration: 520
                        easing.type: Easing.OutCubic
                    }
                    Connections {
                        target: pop
                        function onCurLineChanged() { if (pop.lyricsSynced) lyList.centerOn(pop.curLine, true); }
                    }
                    onVisibleChanged: if (visible && pop.lyricsSynced) Qt.callLater(() => centerOn(pop.curLine, false))
                    boundsBehavior: Flickable.StopAtBounds
                    header: Item { height: pop.lyricsSynced ? lyList.height / 2 - 18 : 4; width: 1 }
                    footer: Item { height: pop.lyricsSynced ? lyList.height / 2 - 18 : 4; width: 1 }
                    onModelChanged: { scrollAnim.stop(); positionViewAtBeginning(); }

                    delegate: Rectangle {
                        id: ln
                        required property var modelData
                        required property int index
                        readonly property bool cur: pop.lyricsSynced && index === pop.curLine
                        readonly property bool past: pop.lyricsSynced && index < pop.curLine
                        readonly property bool seekable: pop.lyricsSynced && modelData.t >= 0 && !!pop.player && pop.player.canSeek
                        width: lyList.width
                        height: lnTxt.implicitHeight + 8
                        radius: Math.max(0, pop.th.radius - 2)
                        color: lnMa.containsMouse && seekable ? Qt.alpha(pop.th.surface2, 0.5) : "transparent"
                        Text {
                            id: lnTxt
                            x: 8
                            y: 4
                            width: (parent.width - 16) / 1.08   // room for the scaled-up current line
                            wrapMode: Text.Wrap
                            text: ln.modelData.s !== "" ? ln.modelData.s : (pop.lyricsSynced ? "♪" : " ")
                            font.family: pop.th.font
                            // size/weight never change, so lines don't re-wrap and the list doesn't jump;
                            // the current line is emphasised with a scale transform instead
                            font.pixelSize: pop.th.px(12)
                            font.weight: Font.DemiBold
                            transformOrigin: Item.Left
                            scale: ln.cur ? 1.08 : 1
                            Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                            color: ln.cur ? pop.th.text : pop.th.subtext0
                            opacity: !pop.lyricsSynced || ln.cur ? 1 : (ln.past ? 0.4 : 0.65)
                            Behavior on opacity { NumberAnimation { duration: 250 } }
                            Behavior on color { ColorAnimation { duration: 250 } }
                        }
                        MouseArea {
                            id: lnMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: ln.seekable ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (ln.seekable) {
                                pop.curLine = ln.index;
                                pop.player.position = Math.round(ln.modelData.t * 1e6);
                                pop.player.updatePosition();
                            }
                        }
                    }
                }

                // soft fade at the top and bottom edges
                Rectangle {
                    visible: lyList.visible
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 26
                    gradient: Gradient {
                        GradientStop { position: 0; color: pop.th.surface0 }
                        GradientStop { position: 1; color: Qt.alpha(pop.th.surface0, 0) }
                    }
                }
                Rectangle {
                    visible: lyList.visible
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 26
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.alpha(pop.th.surface0, 0) }
                        GradientStop { position: 1; color: pop.th.surface0 }
                    }
                }
            }
        }

    }

    // ---------------------------------------------------- open Spotify (top-right)
    Rectangle {
        id: spBtn
        z: 10
        x: parent.width - width + 4         // top-right corner of the popup body
        y: 0
        width: 26; height: 22
        radius: Math.max(0, pop.th.radius - 4)
        color: spMa.containsMouse ? pop.th.surface1 : "transparent"
        opacity: spMa.containsMouse ? 1 : 0.45
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on color { ColorAnimation { duration: 160 } }
        Text {
            anchors.centerIn: parent
            text: !pop.player || String(pop.player.identity).toLowerCase() === "spotify" ? pop.g(0xF1BC) : pop.g(0xF001)
            font.family: pop.th.font
            font.pixelSize: pop.th.px(13)
            color: spMa.containsMouse ? pop.th.text : pop.th.subtext0
        }
        MouseArea { id: spMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pop.openSpotify() }
    }
}
