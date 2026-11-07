import QtQuick
import QtQuick.Layouts

// List row card: glyph, title, subtitle, optional extra content below (e.g. a slider).
// "active" paints it with the accent colour like Serpantinum's selected device.
Rectangle {
    id: card

    property var th
    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property string trailing: ""
    property bool active: false
    property bool clickable: true
    property bool showExtra: true
    default property alias extra: extraCol.data
    signal clicked(var mouse)

    width: parent ? parent.width : 300
    // implicitHeight (not height) so parent layouts re-flow when the extra row shows/hides
    implicitHeight: col.implicitHeight + 20
    radius: th.radius
    readonly property color bg: active ? th.mauve : th.surface0
    readonly property color fg: active ? th.base : th.text
    color: ma.pressed && clickable ? Qt.darker(bg, 1.2) : (ma.containsMouse && clickable ? Qt.lighter(bg, active ? 1.05 : 1.35) : bg)
    Behavior on color { ColorAnimation { duration: 180 } }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        enabled: card.clickable
        cursorShape: card.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => card.clicked(mouse)
    }

    ColumnLayout {
        id: col
        x: 12
        y: 10
        width: parent.width - 24
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Text {
                visible: card.icon !== ""
                text: card.icon
                font.family: card.th.font
                font.pixelSize: card.th.px(18)
                color: card.fg
                Layout.preferredWidth: 20
                horizontalAlignment: Text.AlignHCenter
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: card.title
                    elide: Text.ElideRight
                    font.family: card.th.font
                    font.pixelSize: card.th.px(13)
                    font.bold: true
                    color: card.fg
                }
                Text {
                    visible: card.subtitle !== ""
                    Layout.fillWidth: true
                    text: card.subtitle
                    elide: Text.ElideRight
                    font.family: card.th.font
                    font.pixelSize: card.th.px(10)
                    color: card.active ? Qt.darker(card.fg, 1.0) : card.th.subtext1
                    opacity: card.active ? 0.8 : 1
                }
            }
            Text {
                visible: card.trailing !== ""
                text: card.trailing
                font.family: card.th.font
                font.pixelSize: card.th.px(11)
                color: card.active ? card.fg : card.th.subtext0
            }
        }
        ColumnLayout {
            id: extraCol
            Layout.fillWidth: true
            visible: card.showExtra && children.length > 0
            spacing: 6
        }
    }
}
