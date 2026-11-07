import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Dialogs
import "../nativeqml/QMLTermWidget" as Term

ColumnLayout {
    id: view
    property var th
    property var agent
    property bool ended: false
    property bool inputActive: false
    property bool scrolling: false
    function focusInput() { if (inputActive && !ended) Qt.callLater(() => terminal.forceActiveFocus()); }
    onInputActiveChanged: focusInput()
    function scrollHistory(delta) {
        if (!agent || !delta) return;
        if (delta > 0 || scrolling) {
            if (agent.provider !== "claude" || terminal.terminalUsesMouse)
                session.sendText(delta > 0 ? "\x1b[<64;5;5M" : "\x1b[<65;5;5M");
            else {
                for (let i = 0; i < 3; i++)
                    terminal.simulateKeyPress(delta > 0 ? Qt.Key_Up : Qt.Key_Down,
                                              Qt.ShiftModifier, true, 0, "");
            }
            scrolling = true;
        }
    }
    function returnToInput() {
        if (scrolling) {
            if (agent.provider !== "claude" || terminal.terminalUsesMouse) session.sendText("\x1b[1;5F");
            else terminal.simulateKeyPress(Qt.Key_End, Qt.ShiftModifier, true, 0, "");
            scrolling = false;
        }
        focusInput();
    }
    function pasteText() {
        returnToInput();
        terminal.pasteClipboard();
    }
    function attachFiles(urls) {
        returnToInput();
        for (let url of urls) {
            const path = decodeURIComponent(String(url).replace(/^file:\/\//, ""));
            // Bracketed paste lets the native CLI recognize image paths as attachments.
            session.sendText("\x1b[200~" + "'" + path.replace(/'/g, "'\\''") + "' " + "\x1b[201~");
        }
    }
    Connections {
        target: terminal.Window.window
        function onActiveChanged() { if (terminal.Window.window.active) view.focusInput(); }
    }
    FileDialog {
        id: images
        title: "Прикрепить изображение"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Изображения (*.png *.jpg *.jpeg *.webp *.gif)"]
        onAccepted: view.attachFiles(selectedFiles)
        onRejected: view.focusInput()
    }
    signal restartRequested()
    // the same session in a real terminal: run the helper this view runs (a second tmux client, or attach)
    signal terminalRequested(var args, string cwd)
    property var helperArgs: []
    spacing: 8
    function connectAgent(value, theme, helper) {
        agent = value; th = theme;
        session.shellProgram = "/usr/bin/python3";
        helperArgs = value.kind === "native" ? [helper, value.provider, "native"] : [helper, value.provider, "embed", String(value.pid)];
        session.shellProgramArgs = helperArgs;
        session.initialWorkingDirectory = value.cwd || "/tmp";
        session.startShellProgram();
        Qt.callLater(() => terminal.forceActiveFocus());
    }
    RowLayout {
        Layout.fillWidth: true
        Rectangle {
            implicitWidth: 130; implicitHeight: 28; radius: 5
            color: imageButtonMouse.pressed ? Qt.darker(view.th ? view.th.surface2 : "#555862", 1.15)
                : imageButtonMouse.containsMouse ? (view.th ? view.th.surface2 : "#555862")
                : (view.th ? view.th.surface1 : "#41434a")
            Behavior on color { ColorAnimation { duration: 100 } }
            Text { anchors.centerIn: parent; text: "＋ Изображение"; color: view.th ? view.th.text : "white" }
            MouseArea { id: imageButtonMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: images.open() }
        }
        Rectangle {
            implicitWidth: 130; implicitHeight: 28; radius: 5
            color: pasteButtonMouse.pressed ? Qt.darker(view.th ? view.th.surface2 : "#555862", 1.15)
                : pasteButtonMouse.containsMouse ? (view.th ? view.th.surface2 : "#555862")
                : (view.th ? view.th.surface1 : "#41434a")
            Behavior on color { ColorAnimation { duration: 100 } }
            Text { anchors.centerIn: parent; text: "Вставить текст"; color: view.th ? view.th.text : "white" }
            MouseArea { id: pasteButtonMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.pasteText() }
        }
        Rectangle {
            implicitWidth: 150; implicitHeight: 28; radius: 5
            color: reconnectButtonMouse.pressed ? Qt.darker(view.th ? view.th.surface2 : "#555862", 1.15)
                : reconnectButtonMouse.containsMouse ? (view.th ? view.th.surface2 : "#555862")
                : (view.th ? view.th.surface1 : "#41434a")
            Behavior on color { ColorAnimation { duration: 100 } }
            Text { anchors.centerIn: parent; text: "Переподключить"; color: view.th ? view.th.text : "white" }
            MouseArea { id: reconnectButtonMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.restartRequested() }
        }
        Rectangle {
            implicitWidth: 120; implicitHeight: 28; radius: 5
            color: terminalButtonMouse.pressed ? Qt.darker(view.th ? view.th.surface2 : "#555862", 1.15)
                : terminalButtonMouse.containsMouse ? (view.th ? view.th.surface2 : "#555862")
                : (view.th ? view.th.surface1 : "#41434a")
            Behavior on color { ColorAnimation { duration: 100 } }
            Text { anchors.centerIn: parent; text: "В терминал"; color: view.th ? view.th.text : "white" }
            MouseArea { id: terminalButtonMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: view.terminalRequested(view.helperArgs, view.agent ? view.agent.cwd : "") }
        }

    }
    Text {
        Layout.fillWidth: true
        text: view.agent ? ({claude: "Claude", codex: "Codex", opencode: "OpenCode"}[view.agent.provider] || view.agent.provider) + " · живая сессия · " + view.agent.cwd : "Подключение…"
        color: view.th ? view.th.subtext0 : "#aaaaac"
        font.pixelSize: 13
        elide: Text.ElideMiddle
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: view.th && view.th.barBg ? view.th.barBg : "#1e1f25"
        radius: 6
        clip: true
        Term.QMLTermWidget {
            id: terminal
            anchors.fill: parent
            anchors.margins: 6
            font.family: "monospace"
            font.pointSize: 10
            colorScheme: "Serpantinum"
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                if (view.scrolling) {
                    view.returnToInput();
                    if (event.key === Qt.Key_Escape) { event.accepted = true; return; }
                }
                const pasteKey = event.key === Qt.Key_V || event.key === 0x041c || event.key === 0x043c;
                if (((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && pasteKey) ||
                    ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert)) {
                    view.pasteText(); event.accepted = true; return;
                }
                // Native Ctrl+V reads image clipboard; handle Russian keyboard too.
                if ((event.modifiers & Qt.ControlModifier) &&
                    (event.key === Qt.Key_V || event.key === 0x041c)) {
                    session.sendText("\x16"); event.accepted = true;
                }
            }
            TapHandler { onTapped: view.focusInput() }
            // A MouseArea above the painted terminal consumes the event before
            // TerminalDisplay::wheelEvent can synthesize Up/Down keys.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: wheel => {
                    view.scrollHistory(wheel.angleDelta.y || wheel.pixelDelta.y);
                    wheel.accepted = true;
                }
            }
            DropArea {
                anchors.fill: parent
                onDropped: drop => {
                    if (drop.hasUrls) { view.attachFiles(drop.urls); drop.acceptProposedAction(); }
                }
            }
            session: Term.QMLTermSession {
                id: session
                kbScheme: "serpantinum-chat"
                onFinished: view.ended = true
            }
        }
    }
    Rectangle {
        visible: view.ended
        Layout.fillWidth: true
        implicitHeight: 36
        radius: 6
        color: view.th ? view.th.surface1 : "#41434a"
        Text { anchors.centerIn: parent; text: "Запустить чат"; color: view.th ? view.th.text : "white" }
        MouseArea { anchors.fill: parent; onClicked: view.restartRequested() }
    }
    Text {
        visible: view.ended
        Layout.fillWidth: true
        text: "Сессия завершена. Можно снова запустить чат."
        wrapMode: Text.Wrap
        color: view.th ? view.th.subtext0 : "#aaaaac"
        font.pixelSize: 13
    }
}
