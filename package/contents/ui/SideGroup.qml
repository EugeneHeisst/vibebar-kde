import QtQuick

// Keep every module reachable when a side has less space than its natural width.
Item {
    id: group
    property bool alignRight: false
    property real spacing: 6
    default property alias content: modules.data
    readonly property real naturalWidth: modules.implicitWidth
    readonly property real contentScale: Math.min(1, Math.max(0, width) / Math.max(1, naturalWidth))
    readonly property real contentWidth: naturalWidth * contentScale
    visible: width > 0

    Row {
        id: modules
        objectName: "side-group-content"
        x: group.alignRight ? group.width - width : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: group.spacing
        scale: group.contentScale
        transformOrigin: group.alignRight ? Item.Right : Item.Left
    }
}
