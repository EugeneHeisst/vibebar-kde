import QtQuick

// Serpantinum-style pill button: icon + text, accent background, hover/press darkening,
// width animation and a one-shot "slide up + fade in" appearance.
Rectangle {
    id: pill

    property var th
    property string icon: ""
    property string text: ""
    property bool active: true
    property color accent: active ? th.mauve : th.surface1
    property color fg: active ? th.base : th.subtext0
    property int maxTextWidth: 190
    property int hPadding: 12
    property int appearDelay: 0
    property bool shown: false

    signal clicked(var mouse)
    signal wheeled(var wheel)

    height: 30
    radius: Math.max(0, th.radius - 2)
    implicitWidth: row.implicitWidth + hPadding * 2
    width: implicitWidth
    Behavior on width { NumberAnimation { duration: 480; easing.type: Easing.OutQuint } }

    color: ma.pressed ? Qt.darker(accent, 1.28) : (ma.containsMouse ? Qt.darker(accent, 1.14) : accent)
    Behavior on color { ColorAnimation { duration: 180 } }

    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
    transform: Translate {
        y: pill.shown ? 0 : 15
        Behavior on y { NumberAnimation { duration: 620; easing.type: Easing.OutQuint } }
    }
    Timer { running: true; interval: 150 + pill.appearDelay; onTriggered: pill.shown = true }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7

        IconText {
            objectName: "pill-icon"
            visible: pill.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: pill.icon
            font.pixelSize: pill.th.px(15)
            color: pill.fg
            Behavior on color { ColorAnimation { duration: 180 } }
        }
        Text {
            objectName: "pill-label"
            visible: pill.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, pill.maxTextWidth)
            text: pill.text
            elide: Text.ElideRight
            font.family: pill.th.font
            font.pixelSize: pill.th.px(12)
            font.bold: true
            color: pill.fg
            Behavior on color { ColorAnimation { duration: 180 } }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: mouse => pill.clicked(mouse)
        onWheel: wheel => pill.wheeled(wheel)
    }
}
