import QtQuick

// Segmented tab bar ("Outputs | Inputs | Streams") with a sliding accent highlight.
Rectangle {
    id: tabs

    property var th
    property var model: []
    property int current: 0

    height: 36
    radius: th.radius
    color: th.surface0

    Rectangle {
        x: 3 + tabs.current * (tabs.width - 6) / Math.max(1, tabs.model.length)
        y: 3
        width: (tabs.width - 6) / Math.max(1, tabs.model.length)
        height: tabs.height - 6
        radius: Math.max(0, tabs.th.radius - 3)
        color: tabs.th.mauve
        Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutQuint } }
    }

    Row {
        x: 3
        y: 3
        Repeater {
            model: tabs.model
            delegate: Item {
                required property var modelData
                required property int index
                width: (tabs.width - 6) / Math.max(1, tabs.model.length)
                height: tabs.height - 6
                Rectangle {
                    anchors.fill: parent
                    radius: Math.max(0, tabs.th.radius - 3)
                    color: tabMouse.pressed
                        ? (index === tabs.current ? Qt.darker(tabs.th.mauve, 1.12) : tabs.th.surface1)
                        : (index === tabs.current ? Qt.lighter(tabs.th.mauve, 1.15) : tabs.th.surface2)
                    opacity: tabMouse.containsMouse ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 100 } }
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    font.family: tabs.th.font
                    font.pixelSize: tabs.th.px(12)
                    font.bold: index === tabs.current
                    color: index === tabs.current ? tabs.th.base : tabs.th.subtext0
                    Behavior on color { ColorAnimation { duration: 200 } }
                }
                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tabs.current = index
                }
            }
        }
    }
}
