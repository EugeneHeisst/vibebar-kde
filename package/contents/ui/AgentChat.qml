import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Dialogs

ColumnLayout {
    id: chat
    property var ctl
    property var th
    property int provider: 0
    property bool active: false
    property var states: [({}), ({})]
    property var drafts: ["", ""]
    property var draftExpanded: [false, false]
    property var folders: ["", ""]
    property var attachments: [[], []]
    property var localErrors: ["", ""]
    property var sending: [false, false]
    property bool polling: false
    readonly property var state: states[provider]
    readonly property bool working: state.status === "working" || state.status === "waiting"
    readonly property string py: decodeURIComponent(Qt.resolvedUrl("../code/aichat.py").toString().replace("file://", ""))
    readonly property var pending: state.requests || []
    property var questionAnswers: ({})
    property double now: Date.now() / 1000
    property int spinner: 0
    function elapsed(start, end) {
        const seconds = Math.max(0, Math.floor((end || now) - (start || now)));
        return seconds >= 60 ? Math.floor(seconds / 60) + "м " + seconds % 60 + "с" : seconds + "с";
    }
    Timer { interval: 250; repeat: true; running: chat.working; onTriggered: { chat.now = Date.now() / 1000; chat.spinner = (chat.spinner + 1) % 4; } }
    spacing: 8

    component ActionButton: Controls.Button {
        padding: 8
        topPadding: 5; bottomPadding: 5
        contentItem: Text {
            text: parent.text
            color: chat.th.text
            opacity: parent.enabled ? 1 : 0.4
            font.family: chat.th.font; font.pixelSize: chat.th.px(10)
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
        }
        background: Rectangle {
            color: parent.down ? chat.th.surface2 : parent.hovered ? Qt.lighter(chat.th.surface1, 1.2) : chat.th.surface1
            radius: 5; border.color: chat.th.surface2
        }
    }
    component ChatField: Controls.TextField {
        color: chat.th.text
        placeholderTextColor: chat.th.subtext0
        font.family: chat.th.font; font.pixelSize: chat.th.px(10)
        background: Rectangle { color: chat.th.surface1; radius: 5; border.color: parent.activeFocus ? chat.th.mauve : chat.th.surface2 }
    }
    function pastedLabel(text) {
        const n = text.split("\n").length;
        const tail = n % 100;
        const word = tail >= 11 && tail <= 14 ? "строк" : n % 10 === 1 ? "строка" : n % 10 >= 2 && n % 10 <= 4 ? "строки" : "строк";
        return "Вставлено " + n + " " + word;
    }
    function set(which, index, value) {
        if (chat[which][index] === value) return;
        const copy = chat[which].slice(); copy[index] = value; chat[which] = copy;
    }
    function call(index, action, payload, done) {
        const name = index === 0 ? "claude" : "codex";
        ctl.run("python3 " + ctl.shq(py) + " " + name + " " + action + " " + ctl.shq(JSON.stringify(payload || {})), out => {
            try {
                const r = JSON.parse(out);
                if (r.error) set("localErrors", index, r.error);
                if (done) done(r);
            } catch(e) {
                set("localErrors", index, "Ошибка связи с CLI: " + out.slice(-400));
                if (done) done({error: String(e)});
            }
        });
    }
    function acceptState(index, value) {
        if (states[index].rev && value.rev < states[index].rev) return;
        set("states", index, value);
        if (!folders[index]) set("folders", index, value.cwd || "");
        if (index === provider) syncMessages();
    }
    function poll() {
        if (polling || !ctl) return;
        polling = true;
        call(0, "snapshot", {revisions: {claude: states[0].rev || 0, codex: states[1].rev || 0}}, r => {
            polling = false;
            if (r.states) {
                if (r.states.claude) acceptState(0, r.states.claude);
                if (r.states.codex) acceptState(1, r.states.codex);
            }
        });
    }
    function syncMessages() {
        const messages = state.messages || [];
        const atEnd = conversation.atYEnd || conversation.count === 0;
        if (transcript.count > messages.length) transcript.clear();
        for (let i = 0; i < messages.length; i++) {
            const m = messages[i];
            const value = {role: m.role || "assistant", body: m.text || "", itemStatus: m.status || "",
                           summary: m.summary || (m.text || "").split("\n")[0], startedAt: m.startedAt || 0, finishedAt: m.finishedAt || 0, pictures: JSON.stringify(m.attachments || [])};
            if (i >= transcript.count) transcript.append(value);
            else {
                const old = transcript.get(i);
                for (const k of ["role", "body", "itemStatus", "pictures", "summary", "startedAt", "finishedAt"])
                    if (old[k] !== value[k]) transcript.setProperty(i, k, value[k]);
            }
        }
        if (atEnd) Qt.callLater(() => conversation.positionViewAtEnd());
    }
    function send() {
        const index = provider;
        const text = drafts[index].trim();
        if (working || sending[index] || (!text && !attachments[index].length)) return;
        if (text.length > 200000) { set("localErrors", index, "Максимум 200000 символов в сообщении"); return; }
        set("sending", index, true); set("localErrors", index, "");
        const payload = {cwd: folders[index], attachments: attachments[index]};
        function finish(r) {
            set("sending", index, false);
            if (!r.error) {
                set("drafts", index, ""); set("attachments", index, []); acceptState(index, r);
                Qt.callLater(() => conversation.positionViewAtEnd());
            }
        }
        if (text.length < 8000) { payload.text = text; call(index, "send", payload, finish); return; }
        const token = "qml" + Date.now() + Math.floor(Math.random() * 1000000);
        payload.draftToken = token;
        function chunk(offset) {
            call(index, "stage", {token: token, text: text.slice(offset, offset + 8000), append: offset > 0}, r => {
                if (r.error) { finish(r); return; }
                if (offset + 8000 < text.length) chunk(offset + 8000);
                else call(index, "send", payload, finish);
            });
        }
        chunk(0);
    }
    function attach(path) {
        const index = provider;
        if (sending[index]) return;
        call(index, "attach", {path: String(path)}, r => {
            if (r.attachment) set("attachments", index, attachments[index].concat([r.attachment]));
        });
    }
    function paste() {
        const index = provider;
        if (sending[index]) return;
        call(index, "clipboard", {}, r => {
            if (r.attachment) set("attachments", index, attachments[index].concat([r.attachment]));
            else if (r.text !== undefined) {
                if (provider === index) editor.insert(editor.cursorPosition, r.text);
                else set("drafts", index, drafts[index] + r.text);
            }
        });
    }
    function answer(request, allow) {
        const index = provider;
        const answers = questionAnswers[String(request.id)] || {};
        for (const q of request.questions || []) {
            if (allow && !q.optional && !String(answers[q.id] || "").trim()) {
                set("localErrors", provider, "Ответьте на каждый вопрос"); return;
            }
        }
        call(index, "answer", {id: request.id, allow: allow, answers: answers}, r => {
            if (!r.error) { set("localErrors", index, ""); acceptState(index, r); }
        });
    }
    function remember(requestId, questionId, value) {
        if ((questionAnswers[String(requestId)] || {})[questionId] === value) return;
        const all = Object.assign({}, questionAnswers);
        const values = Object.assign({}, all[String(requestId)] || {});
        values[questionId] = value; all[String(requestId)] = values; questionAnswers = all;
    }
    Component.onCompleted: poll()
    onProviderChanged: { transcript.clear(); syncMessages(); }
    onActiveChanged: if (active) poll()
    Timer { interval: chat.active ? 700 : 4000; repeat: true; running: true; onTriggered: chat.poll() }
    ListModel { id: transcript }
    FileDialog {
        id: imageDialog
        title: "Прикрепить изображения"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Изображения (*.png *.jpg *.jpeg *.webp *.gif)"]
        onAccepted: { for (const url of selectedFiles) chat.attach(url); }
    }
    FolderDialog {
        id: folderDialog
        title: "Папка проекта"
        onAccepted: chat.set("folders", chat.provider, decodeURIComponent(String(selectedFolder).replace("file://", "")))
    }
    RowLayout {
        Layout.fillWidth: true
        ChatField {
            Layout.fillWidth: true
            text: chat.folders[chat.provider]
            placeholderText: "Папка проекта"
            enabled: !chat.working && !chat.sending[chat.provider] && !chat.state.sessionId
            onTextEdited: chat.set("folders", chat.provider, text)
            color: chat.th.text
            font.family: chat.th.font; font.pixelSize: chat.th.px(10)
            background: Rectangle { color: chat.th.surface0; radius: 5 }
        }
        ActionButton { text: "Папка…"; enabled: !chat.working && !chat.sending[chat.provider] && !chat.state.sessionId; onClicked: folderDialog.open() }
    }
    RowLayout {
        Layout.fillWidth: true
        Rectangle {
            width: 8; height: 8; radius: 4
            color: chat.state.status === "waiting" ? chat.th.peach : chat.working ? chat.th.mauve : chat.state.status === "error" ? chat.th.red : chat.th.subtext0
        }
        Text {
            Layout.fillWidth: true
            text: (chat.working ? ["◐ ", "◓ ", "◑ ", "◒ "][chat.spinner] : "") + (({idle: "Готов", working: "Работает", waiting: "Ждёт ответа", completed: "Завершено", interrupted: "Остановлено", error: "Ошибка"})[chat.state.status] || "Подключение…") + (chat.state.startedAt ? " · " + chat.elapsed(chat.state.startedAt, chat.working ? 0 : chat.state.finishedAt || chat.state.startedAt) : "") + (chat.state.outputTokens ? " · ↓ " + chat.state.outputTokens + " токенов" : "")
            color: chat.th.text
            font.family: chat.th.font; font.pixelSize: chat.th.px(11)
        }
        Text { text: chat.state.model || ""; color: chat.th.subtext0; elide: Text.ElideRight; Layout.maximumWidth: 250; font.family: chat.th.font; font.pixelSize: chat.th.px(10) }
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: chat.pending.length ? 240 : 340
        radius: chat.th.radius
        color: chat.th.surface0
        ListView {
            id: conversation
            anchors.fill: parent; anchors.margins: 10
            clip: true; spacing: 12
            model: transcript
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            delegate: Column {
                id: message
                required property string role
                required property string body
                required property string itemStatus
                required property string summary
                required property double startedAt
                required property double finishedAt
                required property string pictures
                property bool expanded: false
                readonly property bool longText: role === "user" && body.length > 1600
                width: conversation.width - 16
                spacing: 4
                Text {
                    visible: message.role !== "tool"
                    text: message.role === "user" ? "Вы" : message.role === "tool" ? "Инструмент · " + ({inProgress:"выполняется", completed:"готово", failed:"ошибка", declined:"отклонено", interrupted:"остановлено"})[message.itemStatus] : (chat.provider === 0 ? "Claude" : "Codex")
                    color: message.role === "tool" ? chat.th.subtext0 : chat.th.mauve
                    font.family: chat.th.font; font.pixelSize: chat.th.px(10); font.bold: true
                }
                ActionButton {
                    visible: message.role === "tool"
                    width: parent.width
                    text: (message.expanded ? "▾ " : "▸ ") + (message.itemStatus === "inProgress" ? ["◐ ", "◓ ", "◑ ", "◒ "][chat.spinner] : message.itemStatus === "failed" ? "✕ " : "✓ ") + message.summary + " · " + (({inProgress:"выполняется", completed:"готово", failed:"ошибка", declined:"отклонено", interrupted:"остановлено"})[message.itemStatus] || message.itemStatus) + (message.startedAt ? " · " + chat.elapsed(message.startedAt, message.finishedAt) : "")
                    contentItem: Text {
                        text: parent.text; color: message.itemStatus === "failed" ? chat.th.red : chat.th.subtext0
                        font.family: chat.th.font; font.pixelSize: chat.th.px(10)
                        elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                    }
                    onClicked: message.expanded = !message.expanded
                }
                Controls.TextArea {
                    visible: message.role !== "tool" || message.expanded
                    width: parent.width
                    readOnly: true; selectByMouse: true
                    text: message.role !== "tool" && message.longText && !message.expanded ? message.body.slice(0, message.role === "tool" ? 500 : 1600) + "…" : message.body
                    textFormat: message.role === "assistant" ? TextEdit.MarkdownText : TextEdit.PlainText; wrapMode: TextEdit.Wrap
                    onLinkActivated: link => Qt.openUrlExternally(link)
                    padding: 0; color: chat.th.text
                    font.family: chat.th.font; font.pixelSize: chat.th.px(11)
                    background: Item {}
                }
                ActionButton { visible: message.longText && message.role !== "tool"; text: message.expanded ? "Свернуть" : message.role === "user" ? chat.pastedLabel(message.body) + " · Развернуть" : "Показать полностью · " + message.body.length + " символов"; onClicked: message.expanded = !message.expanded }
                Flow {
                    width: parent.width; spacing: 6
                    Repeater {
                        model: JSON.parse(message.pictures)
                        delegate: Image {
                            required property var modelData
                            width: 100; height: 68; fillMode: Image.PreserveAspectFit
                            source: modelData.url
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: preview.openImage(parent.source) }
                        }
                    }
                }
            }
            Text {
                anchors.centerIn: parent; visible: conversation.count === 0
                text: "Задачи, файлы и вопросы — прямо здесь"
                color: chat.th.subtext0; font.family: chat.th.font; font.pixelSize: chat.th.px(11)
            }
        }
        DropArea {
            anchors.fill: parent
            onDropped: drop => { if (drop.hasUrls) { for (const url of drop.urls) chat.attach(url); drop.acceptProposedAction(); } }
        }
    }
    Controls.ScrollView {
        visible: chat.pending.length > 0
        Layout.fillWidth: true; Layout.preferredHeight: 240
        contentWidth: availableWidth
        Column {
            width: parent.width; spacing: 8
            Repeater {
                model: chat.pending
                delegate: Column {
                    id: requestCard
                    required property var modelData
                    property bool details: false
                    width: parent.width; spacing: 6
                    Text { width: parent.width; text: (requestCard.modelData.questions.length ? "Вопрос: " : "Нужно разрешение: ") + requestCard.modelData.title; wrapMode: Text.Wrap; color: chat.th.peach; font.family: chat.th.font; font.pixelSize: chat.th.px(11) }
                    ActionButton { text: requestCard.details ? "Скрыть подробности" : "Подробности запроса"; onClicked: requestCard.details = !requestCard.details }
                    Controls.TextArea { visible: requestCard.details; width: parent.width; text: requestCard.details ? requestCard.modelData.detail : String(requestCard.modelData.summary || requestCard.modelData.detail || "").slice(0, 600); readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: chat.th.text; font.family: chat.th.font; font.pixelSize: chat.th.px(10); background: Item {} }
                    Repeater {
                        model: requestCard.modelData.questions
                        delegate: Column {
                            id: question
                            required property var modelData
                            width: parent.width; spacing: 4
                            Text { width: parent.width; text: question.modelData.question; wrapMode: Text.Wrap; color: chat.th.text; font.family: chat.th.font; font.pixelSize: chat.th.px(11) }
                            Repeater {
                                model: question.modelData.options || []
                                delegate: ActionButton {
                                    required property var modelData
                                    width: parent.width
                                    text: modelData.label + (modelData.description ? " · " + modelData.description : "")
                                    contentItem: Text { text: parent.text; wrapMode: Text.Wrap; color: chat.th.text; font.family: chat.th.font; font.pixelSize: chat.th.px(10) }
                                    onClicked: {
                                        if (question.modelData.multiSelect) answerEditor.text = answerEditor.text ? answerEditor.text + ", " + modelData.label : modelData.label;
                                        else answerEditor.text = modelData.label;
                                    }
                                }
                            }
                            ChatField {
                                id: answerEditor
                                width: parent.width
                                placeholderText: "Ваш ответ"
                                text: (chat.questionAnswers[String(requestCard.modelData.id)] || {})[question.modelData.id] || ""
                                onTextChanged: chat.remember(requestCard.modelData.id, question.modelData.id, text)
                                color: chat.th.text; font.family: chat.th.font
                            }
                        }
                    }
                    Row {
                        spacing: 8
                        ActionButton { text: requestCard.modelData.questions.length ? "Ответить" : "Разрешить"; onClicked: chat.answer(requestCard.modelData, true) }
                        ActionButton { text: "Отклонить"; onClicked: chat.answer(requestCard.modelData, false) }
                    }
                }
            }
        }
    }
    Text {
        visible: !!(chat.localErrors[chat.provider] || chat.state.error)
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: chat.localErrors[chat.provider] || chat.state.error || ""
        color: chat.th.red; font.family: chat.th.font; font.pixelSize: chat.th.px(10)
        maximumLineCount: 3; elide: Text.ElideRight
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        visible: chat.attachments[chat.provider].length > 0
        Repeater {
            model: chat.attachments[chat.provider]
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: 94; height: 62; color: chat.th.surface1; radius: 5
                Image { anchors.fill: parent; anchors.margins: 3; source: modelData.url; fillMode: Image.PreserveAspectFit }
                MouseArea { anchors.fill: parent; onClicked: preview.openImage(modelData.url) }
                ActionButton { anchors.right: parent.right; anchors.top: parent.top; width: 24; height: 24; text: "×"; onClicked: { const a = chat.attachments[chat.provider].slice(); a.splice(index, 1); chat.set("attachments", chat.provider, a); } }
            }
        }
    }
    RowLayout {
        visible: chat.drafts[chat.provider].length > 1600
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: chat.pastedLabel(chat.drafts[chat.provider]) + " · " + chat.drafts[chat.provider].length + " символов"
            color: chat.th.subtext0; font.family: chat.th.font; font.pixelSize: chat.th.px(10)
        }
        ActionButton {
            text: chat.draftExpanded[chat.provider] ? "Свернуть" : "Развернуть"
            onClicked: chat.set("draftExpanded", chat.provider, !chat.draftExpanded[chat.provider])
        }
    }
    Controls.ScrollView {
        visible: chat.drafts[chat.provider].length <= 1600 || chat.draftExpanded[chat.provider]
        Layout.fillWidth: true; Layout.preferredHeight: chat.draftExpanded[chat.provider] && chat.drafts[chat.provider].length > 1600 ? 170 : 76
        Controls.TextArea {
            id: editor
            text: chat.drafts[chat.provider]
            onTextChanged: chat.set("drafts", chat.provider, text)
            placeholderText: "Сообщение · Enter — отправить · Shift+Enter — строка · Ctrl+V — вставить"
            wrapMode: TextEdit.Wrap; selectByMouse: true
            enabled: !chat.sending[chat.provider]
            color: chat.th.text; placeholderTextColor: chat.th.subtext0
            font.family: chat.th.font; font.pixelSize: chat.th.px(11)
            background: Rectangle { color: chat.th.surface1; radius: chat.th.radius }
            Keys.onPressed: event => {
                if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_V || event.key === 0x041C || event.key === 0x043C)) { chat.paste(); event.accepted = true; }
            }
            Keys.onReturnPressed: event => { if (event.modifiers & Qt.ShiftModifier) event.accepted = false; else { chat.send(); event.accepted = true; } }
            Keys.onEnterPressed: event => { if (event.modifiers & Qt.ShiftModifier) event.accepted = false; else { chat.send(); event.accepted = true; } }
            DropArea { anchors.fill: parent; onDropped: drop => { if (drop.hasUrls) { for (const url of drop.urls) chat.attach(url); drop.acceptProposedAction(); } } }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        ActionButton { text: "Новый чат"; enabled: !chat.working && !chat.sending[chat.provider]; onClicked: { const index = chat.provider; chat.set("localErrors", index, ""); chat.call(index, "clear", {}, r => { if (!r.error) chat.acceptState(index, r); }); } }
        ActionButton { text: "Изображение…"; enabled: !chat.sending[chat.provider]; onClicked: imageDialog.open() }
        ActionButton { text: "Вставить"; enabled: !chat.sending[chat.provider]; onClicked: chat.paste() }
        Item { Layout.fillWidth: true }
        ActionButton { visible: chat.working; text: "Остановить"; onClicked: { const index = chat.provider; chat.call(index, "stop", {}, r => { if (!r.error) chat.acceptState(index, r); }); } }
        ActionButton { visible: !chat.working; text: chat.sending[chat.provider] ? "Отправка…" : "Отправить"; enabled: !chat.sending[chat.provider] && (!!chat.drafts[chat.provider].trim() || chat.attachments[chat.provider].length > 0); onClicked: chat.send() }
    }
    Controls.Popup {
        id: preview
        parent: Controls.Overlay.overlay
        anchors.centerIn: parent
        width: 560; height: 420; modal: true
        function openImage(url) { fullImage.source = url; open(); }
        background: Rectangle { color: chat.th.barBg; radius: chat.th.radius; border.color: chat.th.surface2 }
        Image { id: fullImage; anchors.fill: parent; fillMode: Image.PreserveAspectFit }
        ActionButton { anchors.top: parent.top; anchors.right: parent.right; text: "Закрыть"; onClicked: preview.close() }
    }
}
