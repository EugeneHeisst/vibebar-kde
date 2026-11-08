import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Templates as Templates

// Native coding agents and their available status information.
// Data: root.ai (code/aistatus.py); providers are selected from the dropdown.
Popup {
    id: pop
    name: "ai"
    contentTopInset: 26
    headerActionGlyph: hasProvider && providers[tab].desktopCommand ? providers[tab].icon : ""
    headerActionText: "Открыть " + providerLabel
    onHeaderActionTriggered: openDesktop()
    readonly property string raiseDesktopHelper: decodeURIComponent(Qt.resolvedUrl("../code/raise.sh").toString().replace("file://", ""))
    function openDesktop() {
        if (!hasProvider) return;
        const entry = providers[tab].desktopEntry;
        const command = ctl.shq(providers[tab].desktopCommand);
        ctl.run(ctl.shq(raiseDesktopHelper) + " 0 " + ctl.shq(entry)
            + " >/dev/null 2>&1 || setsid -f " + command + " >/dev/null 2>&1");
        ctl.popupClosed(name);
    }
    contentWidth: 660
    // Leave room below the bar, including the popup's frame and pinned header.
    readonly property real anchorBottomY: visible && visualParent
        ? visualParent.mapToGlobal(0, visualParent.height).y : Screen.virtualY + 40
    readonly property real maximumContentHeight: Math.max(100,
        Screen.virtualY + (Screen.desktopAvailableHeight || Screen.height || 720) - anchorBottomY
        - 32 - contentTopInset - 12 - 24)
    keepOpen: chatMode
    readonly property bool chatMode: modeTabs.current === 0
    // Add provider entries here; the selector and session loaders share this registry.
    readonly property var providers: (ctl && ctl.aiProviders ? ctl.aiProviders : []).map(p => Object.assign({}, p, {icon: p.key === "codex" ? pop.g(0xF018D) : p.key === "claude" ? "✻" : "⌘"}))
    onProvidersChanged: Qt.callLater(() => {
        providerSelector.currentIndex = 0;
        attachedAgents = providers.map(() => null); nativeStarted = providers.map(() => false);
    })
    readonly property bool hasProvider: tab >= 0 && tab < providers.length
    readonly property string providerKey: hasProvider ? providers[tab].key : ""
    readonly property string providerLabel: hasProvider ? providers[tab].label : ""
    property var attachedAgents: providers.map(() => null)
    property var nativeStarted: providers.map(() => false)
    function ensureNative() {
        if (!visible || !hasProvider || !chatMode || nativeStarted[tab]) return;
        const copy = nativeStarted.slice(); copy[tab] = true; nativeStarted = copy;
    }
    function restartNative(index) {
        const started = nativeStarted.slice(); started[index] = false; nativeStarted = started;
        const attached = attachedAgents.slice(); attached[index] = null; attachedAgents = attached;
        Qt.callLater(() => {
            const next = nativeStarted.slice(); next[index] = true; nativeStarted = next;
        });
    }
    function recoverNative() {
        if (!visible || !hasProvider || !chatMode) return;
        const loader = chatLoaders.itemAt(tab);
        if (loader && loader.item && loader.item.ended) restartNative(tab);
        else ensureNative();
    }
    onChatModeChanged: recoverNative()
    Component.onCompleted: ensureNative()
    readonly property int tab: providerSelector.currentIndex - 1
    property var ai: ({})
    property bool busy: false
    property bool showAgents: false
    property var agents: []
    property string agentsError: ""
    property bool agentsLoading: false
    readonly property string sessionsPy: decodeURIComponent(Qt.resolvedUrl("../code/aisessions.py").toString().replace("file://", ""))
    function loadAgents(openSingle) {
        agentsLoading = true;
        ctl.run("python3 " + ctl.shq(sessionsPy) + " " + providers[tab].key, out => {
            agentsLoading = false;
            try { const r = JSON.parse(out); agents = r.agents || []; agentsError = r.error || ""; if (openSingle && agents.length === 1) openAgent(agents[0]); }
            catch (e) { agentsError = "Не удалось получить список агентов"; }
        });
    }
    function openAgent(agent) {
        if (agent.kind === "popup") {
            const copy = attachedAgents.slice(); copy[tab] = null; attachedAgents = copy;
            showAgents = false; modeTabs.current = 0; ensureNative(); return;
        }
        if (agent.kind !== "background" || !agent.sessionId) {
            agentsError = "Эта сессия запущена в отдельном терминале. Подключение к ней внутри модуля пока недоступно.";
            return;
        }
        const index = tab;
        const started = nativeStarted.slice(); started[index] = false; nativeStarted = started;
        const copy = attachedAgents.slice(); copy[index] = null; attachedAgents = copy;
        Qt.callLater(() => { const next = attachedAgents.slice(); next[index] = agent; attachedAgents = next; ensureNative(); });
        showAgents = false; modeTabs.current = 0;
    }
    onTabChanged: { showAgents = false; agentsError = ""; Qt.callLater(recoverNative); }
    Timer { interval: 3000; repeat: true; running: pop.visible && pop.showAgents; onTriggered: pop.loadAgents() }
    signal refreshRequested()

    function g(cp) { return String.fromCodePoint(cp); }
    readonly property var cur: (hasProvider ? ai[providers[tab].key] : null) || ({})

    // keeps "resets in …" / "updated … ago" ticking while open
    property double now: Date.now()
    Timer { interval: 30000; repeat: true; running: pop.visible; onTriggered: pop.now = Date.now() }
    onVisibleChanged: { if (visible) now = Date.now(); recoverNative(); }

    function dur(sec) {
        sec = Math.max(0, Math.round(sec));
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
        return d ? d + "d " + h + "h" : h ? h + "h " + m + "m" : m + "m";
    }
    function resetText(epoch) {
        if (!epoch) return "";
        const left = epoch - now / 1000;
        if (left <= 0) return "resetting…";
        const d = new Date(epoch * 1000);
        const same = d.toDateString() === new Date(now).toDateString();
        return "resets in " + dur(left) + " · " + Qt.formatDateTime(d, same ? "HH:mm" : "ddd HH:mm");
    }
    function ago(epoch) {
        if (!epoch) return "never";
        const s = now / 1000 - epoch;
        return s < 60 ? "just now" : dur(s) + " ago";
    }
    function cap(s) { return s ? String(s).charAt(0).toUpperCase() + String(s).slice(1) : ""; }
    function planName(p) {
        const m = { pro: "Pro", max: "Max", prolite: "Pro Lite", plus: "Plus", team: "Team", enterprise: "Enterprise", free: "Free" };
        return m[p] || cap(p);
    }

    component InfoRow: RowLayout {
        id: ir
        property string icon: ""
        property string label: ""
        property string value: ""
        visible: value !== ""
        Layout.fillWidth: true
        spacing: 8
        IconText { text: ir.icon; font.pixelSize: pop.th.px(13); color: pop.th.subtext0; Layout.preferredWidth: 18 }
        Text { text: ir.label; font.family: pop.th.font; font.pixelSize: pop.th.px(11); color: pop.th.subtext0 }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideLeft
            text: ir.value
            font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.bold: true
            color: pop.th.text
        }
    }

    Controls.ScrollView {
        id: contentScroll
        objectName: "ai-popup-scroll"
        width: parent.width
        height: Math.min(aiContent.implicitHeight, pop.maximumContentHeight)
        contentWidth: availableWidth
        clip: true

    ColumnLayout {
        id: aiContent
        width: contentScroll.availableWidth
        spacing: 12

        Templates.ComboBox {
            id: providerSelector
            objectName: "ai-provider-selector"
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            model: ["Не выбрано"].concat(pop.providers.map(p => p.label))
            currentIndex: 0
            leftPadding: 12
            rightPadding: 36
            font.family: pop.th.font
            font.pixelSize: pop.th.px(12)
            contentItem: TextInput {
                readOnly: true; enabled: false; cursorVisible: false
                text: providerSelector.displayText
                font: providerSelector.font
                color: pop.th.text
                verticalAlignment: Text.AlignVCenter
                clip: true
            }
            indicator: Text {
                x: providerSelector.width - width - 12
                anchors.verticalCenter: parent.verticalCenter
                text: "⌄"
                font.pixelSize: 20
                color: pop.th.subtext0
            }
            background: Rectangle {
                radius: pop.th.radius
                color: providerSelector.hovered ? pop.th.surface1 : pop.th.surface0
                border.width: providerSelector.activeFocus ? 1 : 0
                border.color: pop.th.mauve
            }
            delegate: Controls.ItemDelegate {
                required property string modelData
                required property int index
                width: providerSelector.width - 8
                height: 36
                highlighted: providerSelector.highlightedIndex === index
                contentItem: Text {
                    text: modelData
                    font: providerSelector.font
                    color: providerSelector.currentIndex === index ? pop.th.mauve : pop.th.text
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Math.max(0, pop.th.radius - 3)
                    color: parent.highlighted ? pop.th.surface2 : "transparent"
                }
            }
            popup: Controls.Popup {
                y: providerSelector.height + 6
                width: providerSelector.width
                padding: 4
                implicitHeight: contentItem.implicitHeight + 8
                popupType: Controls.Popup.Item
                contentItem: ListView {
                    implicitHeight: contentHeight
                    model: providerSelector.popup.visible ? providerSelector.delegateModel : null
                    currentIndex: providerSelector.highlightedIndex
                    clip: true
                }
                background: Rectangle {
                    color: pop.th.surface0
                    radius: pop.th.radius
                    border.color: pop.th.surface2
                }
            }
        }

        Text {
            visible: !pop.hasProvider
            Layout.fillWidth: true
            Layout.preferredHeight: 120
            text: "Выберите CLI в списке выше, чтобы открыть чат или посмотреть статус."
            color: pop.th.subtext0
            font.family: pop.th.font
            font.pixelSize: pop.th.px(12)
            wrapMode: Text.Wrap
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
        }

        STabs {
            id: modeTabs
            objectName: "ai-mode-tabs"
            visible: pop.hasProvider
            th: pop.th
            Layout.fillWidth: true
            model: ["Чат", "Статус"]
        }

        Repeater {
            id: chatLoaders
            model: pop.providers.length
            delegate: Loader {
                id: nativeLoader
                objectName: "ai-chat-loader-" + index
                required property int index
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? Math.min(540, Math.max(0,
                    pop.maximumContentHeight - providerSelector.height - modeTabs.height - 24)) : 0
                visible: pop.chatMode && pop.tab === index
                active: !!pop.nativeStarted[index]
                source: "AttachedAgent.qml"
                Binding {
                    target: nativeLoader.item
                    property: "inputActive"
                    value: pop.visible && pop.chatMode && pop.tab === index
                    when: nativeLoader.item !== null
                }
                Connections {
                    target: nativeLoader.item
                    function onRestartRequested() { pop.restartNative(index); }
                }
                onLoaded: {
                    item.terminalRequested.connect((args, cwd) => pop.ctl.run(
                        "setsid -f kitty " + (cwd ? "--directory " + pop.ctl.shq(cwd) + " " : "") + "python3 "
                        + args.map(a => pop.ctl.shq(a)).join(" ") + " >/dev/null 2>&1 # " + Date.now()));
                    item.connectAgent(pop.attachedAgents[index] || {kind: "native", provider: pop.providers[index].key, cwd: ""}, pop.th, pop.sessionsPy)
                }
            }
        }
        ColumnLayout {
            visible: pop.hasProvider && !pop.chatMode
            Layout.fillWidth: true
            spacing: 12
        // ------------------------------------------------------- account card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: acc.implicitHeight + 24
            radius: pop.th.radius
            color: pop.th.surface0
            RowLayout {
                id: acc
                x: 12; y: 12
                width: parent.width - 24
                spacing: 12
                Rectangle {
                    width: 44; height: 44
                    radius: Math.max(0, pop.th.radius - 2)
                    color: pop.th.mauve
                    IconText {
                        anchors.centerIn: parent
                        text: pop.hasProvider ? pop.providers[pop.tab].icon : ""
                        font.pixelSize: pop.th.px(22)
                        color: pop.th.base
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: pop.providerLabel
                        font.family: pop.th.font; font.pixelSize: pop.th.px(14); font.bold: true
                        color: pop.th.text
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: pop.cur.installed === false ? "Not installed"
                            : pop.providerKey === "opencode" ? "Модель и провайдер выбираются в чате: /models"
                            : [pop.planName(pop.cur.plan), pop.cur.email].filter(s => !!s).join(" · ") || "Not logged in"
                        font.family: pop.th.font; font.pixelSize: pop.th.px(11)
                        color: pop.th.subtext0
                    }
                }
                Rectangle {                     // running interactive sessions
                    visible: (pop.cur.sessions || 0) > 0
                    height: 24
                    width: sesTxt.implicitWidth + 16
                    radius: Math.max(0, pop.th.radius - 4)
                    color: Qt.alpha(pop.th.mauve, sesMouse.containsMouse ? 0.32 : 0.18)
                    Text {
                        id: sesTxt
                        anchors.centerIn: parent
                        text: "● " + pop.cur.sessions + " running"
                        font.family: pop.th.font; font.pixelSize: pop.th.px(10); font.bold: true
                        color: pop.th.mauve
                    }
                    MouseArea {
                        id: sesMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { pop.showAgents = !pop.showAgents; if (pop.showAgents) pop.loadAgents(true); }
                        Controls.ToolTip.visible: containsMouse
                        Controls.ToolTip.text: "Открыть чат работающего агента"
                    }
                }
            }
        }

        ColumnLayout {
            visible: pop.showAgents
            Layout.fillWidth: true
            spacing: 6
            Text { text: "Работающие агенты"; color: pop.th.text; font.family: pop.th.font; font.pixelSize: pop.th.px(12) }
            Text {
                visible: !!pop.agentsError || !pop.agents.length
                text: pop.agentsError || (pop.agentsLoading ? "Загрузка…" : "Работающих агентов больше нет")
                Layout.fillWidth: true; wrapMode: Text.Wrap
                color: pop.th.subtext0; font.family: pop.th.font; font.pixelSize: pop.th.px(10)
            }
            Repeater {
                model: pop.agents
                delegate: Controls.Button {
                    required property var modelData
                    Layout.fillWidth: true
                    padding: 10
                    contentItem: Column {
                        spacing: 3
                        Text { text: (pop.providers.find(p => p.key === modelData.provider) || {}).label + " · " + ({popup:"Чат в баре", background:"Фоновая сессия · открыть чат", terminal:"Сессия в терминале"})[modelData.kind] + " · " + modelData.pid; color: pop.th.text; font.family: pop.th.font; font.pixelSize: pop.th.px(10) }
                        Text { width: parent.width; text: modelData.cwd; elide: Text.ElideMiddle; color: pop.th.subtext0; font.family: pop.th.font; font.pixelSize: pop.th.px(10) }
                    }
                    background: Rectangle { color: parent.hovered ? pop.th.surface2 : pop.th.surface1; radius: 5 }
                    onClicked: pop.openAgent(modelData)
                }
            }
        }

        // ------------------------------------------------------------- limits
        Text {
            text: "Usage limits"
            visible: pop.providerKey !== "opencode"
            font.family: pop.th.font; font.pixelSize: pop.th.px(14); font.bold: true
            color: pop.th.mauve
        }
        Repeater {
            model: pop.cur.limits || []
            delegate: ColumnLayout {
                id: lim
                required property var modelData
                readonly property real frac: Math.min(1, (modelData.percent || 0) / 100)
                Layout.fillWidth: true
                spacing: 5
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: lim.modelData.name; font.family: pop.th.font; font.pixelSize: pop.th.px(12); font.bold: true; color: pop.th.text; Layout.fillWidth: true }
                    Text {
                        text: lim.modelData.percent + "% used"
                        font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.bold: true
                        color: lim.frac >= 0.85 ? pop.th.red : pop.th.subtext0
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 8
                    radius: 4
                    color: pop.th.surface2
                    Rectangle {
                        height: parent.height
                        radius: 4
                        width: Math.max(height, parent.width * lim.frac)
                        color: lim.frac >= 0.85 ? pop.th.red : pop.th.mauve
                        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                    }
                }
                Text {
                    text: pop.resetText(lim.modelData.resets)
                    font.family: pop.th.font; font.pixelSize: pop.th.px(10)
                    color: pop.th.subtext0
                    opacity: 0.85
                }
            }
        }
        Text {
            visible: !(pop.cur.limits && pop.cur.limits.length)
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: pop.providerKey === "opencode" ? "Лимиты зависят от выбранного провайдера. У локальной модели нет облачной квоты."
                : pop.busy && !pop.cur.version ? "Loading…"
                : "No limit data" + (pop.cur.stale ? " — the login token has expired; run " + pop.providerKey + " once to refresh it" : "")
            font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.italic: true
            color: pop.th.subtext0
        }

        // ------------------------------------------------------------ details
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: det.implicitHeight + 20
            radius: pop.th.radius
            color: pop.th.surface0
            ColumnLayout {
                id: det
                x: 12; y: 10
                width: parent.width - 24
                spacing: 6
                InfoRow { icon: pop.g(0xF0AA2); label: "Version"; value: pop.cur.version || "" }
                InfoRow { icon: pop.g(0xF06A9); label: "Model"; value: pop.cur.model || pop.cur.lastModel || (pop.providerKey === "opencode" ? "Выбирается в чате" : "default") }
                InfoRow { icon: pop.g(0xF0E7); label: "Effort"; value: pop.cap(pop.cur.effort) }
                InfoRow { icon: pop.g(0xF0996); label: "Approvals"; value: pop.cur.approval || "" }
                InfoRow { icon: pop.g(0xF0EF5); label: "Sandbox"; value: pop.cur.sandbox || "" }
                InfoRow { icon: pop.g(0xF0150); label: "Last active"; value: pop.cur.lastActive ? pop.ago(pop.cur.lastActive) : "" }
                InfoRow { icon: pop.g(0xF01D7); label: "Organization"; value: pop.cur.org || "" }
                InfoRow { icon: pop.g(0xF0954); label: "Credits"; value: pop.cur.credits || "" }
            }
        }

        // ------------------------------------------------------------- footer
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: (pop.cur.stale && pop.cur.limitsAt ? "Limits from " + pop.ago(pop.cur.limitsAt) : "Updated " + pop.ago(pop.ai.at))
                font.family: pop.th.font; font.pixelSize: pop.th.px(10)
                color: pop.th.subtext0
                opacity: 0.8
            }
            Rectangle {
                height: 28
                width: rfRow.implicitWidth + 20
                radius: Math.max(0, pop.th.radius - 2)
                color: rfMa.pressed ? Qt.darker(pop.th.surface1, 1.2) : (rfMa.containsMouse ? Qt.lighter(pop.th.surface1, 1.3) : pop.th.surface1)
                Row {
                    id: rfRow
                    anchors.centerIn: parent
                    spacing: 6
                    IconText {
                        id: rfIcon
                        text: pop.g(0xF0450)
                        font.pixelSize: pop.th.px(13)
                        color: pop.th.subtext0
                        anchors.verticalCenter: parent.verticalCenter
                        RotationAnimation on rotation { running: pop.busy; from: 0; to: 360; duration: 900; loops: Animation.Infinite; onStopped: rfIcon.rotation = 0 }
                    }
                    Text { text: "Refresh"; font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.bold: true; color: pop.th.subtext0; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: rfMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pop.refreshRequested() }
            }
        }
        }
    }
    }
}
