pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

ColumnLayout {
    id: pane
    property var ctl
    property var th
    readonly property var alarms: ctl.clockTimer.alarms || []
    property bool editing: false
    property bool saving: false
    property string editingId: ""
    property int repeatDays: 0
    property string confirmingDelete: ""
    readonly property bool showForm: editing || alarms.length === 0
    onAlarmsChanged: if (!saving && editingId && !alarms.some(alarm => alarm.id === editingId)) beginEdit(null)
    spacing: 12

    function beginEdit(alarm) {
        editingId = alarm ? alarm.id : "";
        hours.value = alarm ? String(alarm.hours).padStart(2, "0") : "07";
        minutes.value = alarm ? String(alarm.minutes).padStart(2, "0") : "00";
        alarmName.text = alarm ? alarm.label : "";
        repeatDays = alarm ? alarm.days : 0;
        confirmingDelete = "";
        ctl.timerError = "";
        editing = true;
    }
    function saveAlarm() {
        const payload = { hours: parseInt(hours.value, 10), minutes: parseInt(minutes.value, 10),
            days: repeatDays, label: alarmName.text || "Будильник" };
        if (editingId) payload.id = editingId;
        saving = true;
        ctl.timerAction(editingId ? "alarm-update" : "alarm-create", JSON.stringify(payload));
    }
    // Keep the form on errors; close it only after the daemon accepted a change.
    Connections {
        target: pane.ctl
        function onTimerBusyChanged() {
            if (pane.saving && !pane.ctl.timerBusy) {
                if (pane.ctl.timerError === "") pane.editing = false;
                pane.saving = false;
            }
        }
    }
    Timer { id: deleteTimeout; interval: 3000; onTriggered: pane.confirmingDelete = "" }

    component Action: Rectangle {
        id: action
        property string label: ""
        property bool highlighted: false
        property bool danger: false
        signal clicked()
        implicitWidth: text.implicitWidth + 20
        implicitHeight: 34
        radius: Math.max(0, pane.th.radius - 2)
        enabled: !pane.ctl.timerBusy
        opacity: enabled ? 1 : .5
        color: highlighted ? pane.th.mauve : ma.containsMouse ? pane.th.surface2 : pane.th.surface1
        Text {
            id: text
            anchors.centerIn: parent
            text: action.label
            font.family: pane.th.font
            font.pixelSize: pane.th.px(11)
            color: action.highlighted ? pane.th.base : action.danger ? pane.th.red : pane.th.text
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: action.clicked() }
    }
    component TimeField: Rectangle {
        id: field
        property alias value: input.text
        property string unit
        property int maximum
        readonly property bool valid: input.acceptableInput
        Layout.fillWidth: true
        implicitHeight: 76
        radius: pane.th.radius
        color: pane.th.surface0
        border.width: input.activeFocus ? 1 : 0
        border.color: pane.th.mauve
        Column {
            anchors.centerIn: parent
            spacing: 3
            TextInput {
                id: input
                text: "00"
                width: 64
                horizontalAlignment: TextInput.AlignHCenter
                selectByMouse: true
                font.family: pane.th.font
                font.pixelSize: 32
                color: pane.th.text
                selectionColor: pane.th.mauve
                selectedTextColor: pane.th.base
                validator: IntValidator { bottom: 0; top: field.maximum }
                inputMethodHints: Qt.ImhDigitsOnly
                onEditingFinished: if (acceptableInput) text = String(parseInt(text, 10)).padStart(2, "0")
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: field.unit; font.family: pane.th.font; font.pixelSize: pane.th.px(11); color: pane.th.subtext1 }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: pane.showForm ? (pane.editingId ? "Изменить будильник" : "Новый будильник") : "Будильники"
            font.family: pane.th.font
            font.pixelSize: pane.th.px(16)
            font.bold: true
            color: pane.th.text
        }
        Action { objectName: "alarm-new"; visible: !pane.showForm; label: "+ Новый"; onClicked: pane.beginEdit(null) }
    }

    Flickable {
        visible: !pane.showForm
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(alarmList.implicitHeight, 300)
        contentWidth: width
        contentHeight: alarmList.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
        ColumnLayout {
            id: alarmList
            width: parent.width
            spacing: 8
            Repeater {
                model: pane.alarms
                delegate: Rectangle {
                    id: card
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: cardBody.implicitHeight + 24
                    color: pane.th.surface0
                    radius: pane.th.radius
                    border.width: modelData.ringing ? 1 : 0
                    border.color: pane.th.red
                    ColumnLayout {
                        id: cardBody
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: card.modelData.time; font.family: pane.th.font; font.pixelSize: 30; color: card.modelData.enabled ? pane.th.text : pane.th.subtext1 }
                            Item { Layout.fillWidth: true }
                            Action {
                                objectName: "alarm-toggle-" + card.modelData.id
                                label: card.modelData.enabled ? "Вкл" : "Выкл"
                                highlighted: card.modelData.enabled
                                onClicked: pane.ctl.timerAction("alarm-toggle", card.modelData.id)
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: (card.modelData.label ? card.modelData.label + " · " : "")
                                + (card.modelData.ringing ? "Звонит" : card.modelData.snoozed ? "Отложен" : card.modelData.repeat)
                            elide: Text.ElideRight
                            font.family: pane.th.font
                            font.pixelSize: pane.th.px(11)
                            color: card.modelData.ringing ? pane.th.red : pane.th.subtext1
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Action {
                                objectName: "alarm-edit-" + card.modelData.id
                                Layout.fillWidth: true
                                visible: !card.modelData.ringing
                                label: "Изменить"
                                onClicked: pane.beginEdit(card.modelData)
                            }
                            Action {
                                objectName: "alarm-delete-" + card.modelData.id
                                Layout.fillWidth: true
                                visible: !card.modelData.ringing
                                danger: true
                                label: pane.confirmingDelete === card.modelData.id ? "Удалить?" : "Удалить"
                                onClicked: {
                                    if (pane.confirmingDelete === card.modelData.id) {
                                        pane.ctl.timerAction("alarm-delete", card.modelData.id);
                                        pane.confirmingDelete = "";
                                    } else { pane.confirmingDelete = card.modelData.id; deleteTimeout.restart(); }
                                }
                            }
                            Action {
                                objectName: "alarm-dismiss-" + card.modelData.id
                                visible: card.modelData.ringing
                                Layout.fillWidth: true
                                highlighted: true
                                label: "Выключить"
                                onClicked: pane.ctl.timerAction("alarm-dismiss", card.modelData.id)
                            }
                            Action {
                                objectName: "alarm-snooze-" + card.modelData.id
                                visible: card.modelData.ringing
                                Layout.fillWidth: true
                                label: "+" + (card.modelData.snoozeMinutes || 5) + " мин"
                                onClicked: pane.ctl.timerAction("alarm-snooze", card.modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }

    ColumnLayout {
        visible: pane.showForm
        Layout.fillWidth: true
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            TimeField { id: hours; objectName: "alarm-hours"; unit: "часы"; maximum: 23; value: "07" }
            Text { text: ":"; font.pixelSize: 28; color: pane.th.subtext1 }
            TimeField { id: minutes; objectName: "alarm-minutes"; unit: "минуты"; maximum: 59 }
        }
        Controls.TextField {
            id: alarmName
            objectName: "alarm-label"
            Layout.fillWidth: true
            Layout.preferredHeight: 38
            placeholderText: "Название (необязательно)"
            maximumLength: 120
            color: pane.th.text
            placeholderTextColor: pane.th.subtext1
            font.family: pane.th.font
            font.pixelSize: pane.th.px(11)
            leftPadding: 12
            background: Rectangle { color: pane.th.surface0; radius: pane.th.radius; border.color: alarmName.activeFocus ? pane.th.mauve : "transparent" }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
                Action {
                    required property string modelData
                    required property int index
                    objectName: "alarm-day-" + index
                    Layout.fillWidth: true
                    implicitWidth: 0
                    label: modelData
                    highlighted: (pane.repeatDays & (1 << index)) !== 0
                    onClicked: pane.repeatDays = pane.repeatDays ^ (1 << index)
                }
            }
        }
        Text {
            Layout.fillWidth: true
            text: pane.repeatDays === 0 ? "Один раз · ближайшее выбранное время" : pane.repeatDays === 127 ? "Каждый день" : "Повторять в выбранные дни"
            wrapMode: Text.Wrap
            font.family: pane.th.font
            font.pixelSize: pane.th.px(11)
            color: pane.th.subtext1
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Action { objectName: "alarm-cancel"; visible: pane.alarms.length > 0; label: "Назад"; onClicked: pane.editing = false }
            Action {
                objectName: "alarm-save"
                Layout.fillWidth: true
                label: pane.editingId ? "Сохранить" : "Добавить будильник"
                highlighted: true
                enabled: !pane.ctl.timerBusy && hours.valid && minutes.valid
                onClicked: { if (!pane.editing) pane.editing = true; pane.saveAlarm(); }
            }
        }
    }
}
