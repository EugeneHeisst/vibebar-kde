pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

Popup {
    id: pop
    name: "timer"
    contentWidth: 340
    contentTopInset: 26
    keepOpen: modeSelector.popup.visible

    property alias mode: modeSelector.currentIndex
    property string selectedId: ""
    property bool creating: false
    property bool awaitingNew: false
    property var previousIds: []
    readonly property var timers: ctl.clockTimer.timers || []
    readonly property var current: {
        for (const timer of timers) if (timer.id === selectedId) return timer;
        return timers.length ? timers[0] : null;
    }
    readonly property bool newTimer: creating || !current
    onTimersChanged: if (awaitingNew) {
        const added = timers.find(t => previousIds.indexOf(t.id) < 0);
        if (added) { selectedId = added.id; awaitingNew = false; creating = false; }
    }

    onVisibleChanged: if (visible) {
        creating = false;
        awaitingNew = false;
        ctl.timerError = "";
        const active = timers.filter(t => t.running).sort((a, b) => a.remaining - b.remaining);
        if (active.length) selectedId = active[0].id;
    }
    function act(action) { if (current) ctl.timerAction(action, current.id); }
    function selectNext(direction) {
        const index = timers.findIndex(t => t.id === current.id);
        selectedId = timers[(index + direction + timers.length) % timers.length].id;
    }
    function g(cp) { return String.fromCodePoint(cp); }

    component TimerButton: Rectangle {
        id: button
        property string label: ""
        property bool highlighted: false
        signal clicked()
        implicitWidth: buttonText.implicitWidth + 24
        implicitHeight: 36
        radius: Math.max(0, pop.th.radius - 2)
        enabled: !pop.ctl.timerBusy
        opacity: enabled ? 1 : 0.5
        readonly property color background: highlighted ? pop.th.mauve : pop.th.surface1
        color: mouse.pressed ? Qt.darker(background, 1.2) : mouse.containsMouse ? Qt.lighter(background, 1.15) : background
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: buttonText
            anchors.centerIn: parent
            text: button.label
            font.family: pop.th.font
            font.pixelSize: pop.th.px(12)
            color: button.highlighted ? pop.th.base : pop.th.text
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    component DurationField: Rectangle {
        id: field
        property alias value: input.text
        property string unit: ""
        Layout.fillWidth: true
        implicitHeight: 70
        radius: pop.th.radius
        color: pop.th.surface0
        border.width: input.activeFocus ? 1 : 0
        border.color: pop.th.mauve
        Column {
            anchors.centerIn: parent
            spacing: 2
            TextInput {
                id: input
                width: 64
                text: "0"
                horizontalAlignment: TextInput.AlignHCenter
                selectByMouse: true
                font.family: pop.th.font
                font.pixelSize: 28
                color: pop.th.text
                selectionColor: pop.th.mauve
                selectedTextColor: pop.th.base
                validator: IntValidator { bottom: 0; top: field.unit === "мин" ? 9999 : 59 }
                inputMethodHints: Qt.ImhDigitsOnly
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: field.unit
                font.family: pop.th.font
                font.pixelSize: pop.th.px(11)
                color: pop.th.subtext1
            }
        }
    }

    ColumnLayout {
        width: parent.width
        spacing: 14
        Controls.ComboBox {
            id: modeSelector
            objectName: "clock-mode-selector"
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            model: ["Таймер", "Будильник"]
            currentIndex: 0
            leftPadding: 12
            rightPadding: 36
            font.family: pop.th.font
            font.pixelSize: pop.th.px(12)
            contentItem: TextInput {
                text: modeSelector.displayText
                font: modeSelector.font
                color: pop.th.text
                readOnly: true
                enabled: false
                autoScroll: false
                selectByMouse: false
                activeFocusOnPress: false
                cursorVisible: false
                verticalAlignment: TextInput.AlignVCenter
            }
            indicator: Text {
                x: modeSelector.width - width - 12
                anchors.verticalCenter: parent.verticalCenter
                text: "⌄"
                font.pixelSize: 20
                color: pop.th.subtext0
            }
            background: Rectangle {
                radius: pop.th.radius
                color: modeSelector.hovered ? pop.th.surface1 : pop.th.surface0
                border.width: modeSelector.activeFocus ? 1 : 0
                border.color: pop.th.mauve
            }
            delegate: Controls.ItemDelegate {
                id: modeDelegate
                required property string modelData
                required property int index
                width: modeSelector.width - 8
                height: 36
                highlighted: modeSelector.highlightedIndex === index
                contentItem: Text {
                    text: modeDelegate.modelData
                    font: modeSelector.font
                    color: modeSelector.currentIndex === modeDelegate.index ? pop.th.mauve : pop.th.text
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: Math.max(0, pop.th.radius - 3)
                    color: modeDelegate.highlighted ? pop.th.surface2 : "transparent"
                }
            }
            popup: Controls.Popup {
                parent: modeSelector
                popupType: Controls.Popup.Item
                y: modeSelector.height + 6
                width: modeSelector.width
                padding: 4
                implicitHeight: contentItem.implicitHeight + 8
                contentItem: ListView {
                    implicitHeight: contentHeight
                    model: modeSelector.popup.visible ? modeSelector.delegateModel : null
                    currentIndex: modeSelector.highlightedIndex
                    clip: true
                }
                background: Rectangle {
                    color: pop.th.surface0
                    radius: pop.th.radius
                    border.color: pop.th.surface2
                }
            }
        }
        ColumnLayout {
            visible: modeSelector.currentIndex === 0
            Layout.fillWidth: true
            spacing: 14
            RowLayout {
                Layout.fillWidth: true
                TimerButton { visible: !pop.newTimer && pop.timers.length > 1; label: "‹"; onClicked: pop.selectNext(-1) }
                Text {
                    Layout.fillWidth: true
                    text: pop.newTimer ? "Новый таймер" : pop.current.label || "Таймер"
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(16)
                    font.bold: true
                    color: pop.th.text
                }
                TimerButton { visible: !pop.newTimer && pop.timers.length > 1; label: "›"; onClicked: pop.selectNext(1) }
            }

            Item {
                visible: !pop.newTimer
                Layout.fillWidth: true
                implicitHeight: 226
                Canvas {
                    id: ring
                    anchors.centerIn: parent
                    width: 214; height: 214
                    readonly property real fraction: pop.current ? Math.max(0, Math.min(1, pop.current.remaining / Math.max(1, pop.current.length))) : 0
                    readonly property color trackColor: pop.th.surface2
                    readonly property color progressColor: pop.current && pop.current.ringing ? pop.th.red : pop.th.mauve
                    onFractionChanged: requestPaint()
                    onTrackColorChanged: requestPaint()
                    onProgressColorChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.lineWidth = 4;
                        ctx.strokeStyle = trackColor;
                        ctx.beginPath(); ctx.arc(107, 107, 102, 0, 2 * Math.PI); ctx.stroke();
                        ctx.strokeStyle = progressColor;
                        ctx.lineCap = "round";
                        ctx.beginPath(); ctx.arc(107, 107, 102, -Math.PI / 2, -Math.PI / 2 + fraction * 2 * Math.PI); ctx.stroke();
                    }
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 5
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: pop.current ? pop.current.text : "00:00"
                        font.family: pop.th.font
                        font.pixelSize: text.length > 5 ? 34 : 44
                        color: pop.th.text
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: !pop.current ? "" : pop.current.ringing ? "Время вышло" : pop.current.running ? "Идёт отсчёт" : pop.current.remaining === pop.current.length ? "Готов к запуску" : "На паузе"
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(11)
                        color: pop.th.subtext1
                    }
                }
            }

            RowLayout {
                visible: !pop.newTimer
                Layout.fillWidth: true
                spacing: 8
                TimerButton {
                    objectName: "timer-toggle"
                    Layout.fillWidth: true
                    highlighted: true
                    label: pop.current && pop.current.ringing ? "Выключить" : pop.current && pop.current.running ? "Пауза" : "Старт"
                    onClicked: pop.act(pop.current.ringing ? "dismiss" : "toggle")
                }
                TimerButton { objectName: "timer-reset"; Layout.fillWidth: true; label: "Сброс"; onClicked: pop.act("reset") }
                TimerButton { objectName: "timer-add-minute"; Layout.fillWidth: true; label: "+1 мин"; onClicked: pop.act("add-minute") }
            }
            RowLayout {
                visible: !pop.newTimer
                Layout.fillWidth: true
                spacing: 8
                TimerButton {
                    objectName: "timer-loop"
                    Layout.fillWidth: true
                    label: pop.g(0xF0456) + " Повтор"
                    highlighted: !!pop.current && pop.current.looping
                    onClicked: pop.act("loop")
                }
                TimerButton { objectName: "timer-new"; Layout.fillWidth: true; label: "+ Новый"; onClicked: pop.creating = true }
            }

            ColumnLayout {
                visible: pop.newTimer
                Layout.fillWidth: true
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    DurationField { id: minutes; unit: "мин"; value: "20" }
                    DurationField { id: seconds; unit: "сек" }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [5, 10, 20, 30]
                        TimerButton {
                            required property int modelData
                            objectName: "timer-preset-" + modelData
                            Layout.fillWidth: true
                            label: modelData + " мин"
                            onClicked: { minutes.value = String(modelData); seconds.value = "0"; }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    TimerButton { visible: !!pop.current; label: "Назад"; onClicked: pop.creating = false }
                    TimerButton {
                        objectName: "timer-create"
                        Layout.fillWidth: true
                        highlighted: true
                        label: "Запустить"
                        enabled: !pop.ctl.timerBusy && ((parseInt(minutes.value) || 0) * 60 + (parseInt(seconds.value) || 0)) > 0
                        onClicked: {
                            const duration = (parseInt(minutes.value) || 0) * 60 + (parseInt(seconds.value) || 0);
                            pop.previousIds = pop.timers.map(t => t.id);
                            pop.awaitingNew = true;
                            pop.ctl.timerAction("create", String(duration));
                        }
                    }
                }
            }
        }
        AlarmPane {
            objectName: "alarm-pane"
            visible: modeSelector.currentIndex === 1
            Layout.fillWidth: true
            ctl: pop.ctl
            th: pop.th
        }
        Text {
            visible: pop.ctl.timerError !== ""
            Layout.fillWidth: true
            text: pop.ctl.timerError
            wrapMode: Text.Wrap
            font.family: pop.th.font
            font.pixelSize: pop.th.px(11)
            color: pop.th.red
        }
    }
}
