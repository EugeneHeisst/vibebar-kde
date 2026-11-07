import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Tray app menu (DBusMenu) rendered Serpantinum-style instead of a native KDE menu.
Popup {
    pinnable: false
    id: pop
    name: "traymenu"
    contentWidth: 280

    property var trayItem: null        // entry from serp-tray.json
    property string trayPy: ""
    property var layout: []
    property bool loading: false
    property var expanded: ({})

    function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function g(cp) { return String.fromCodePoint(cp); }

    function load() {
        layout = [];
        expanded = {};
        if (!trayItem || !trayItem.menu) return;
        loading = true;
        ctl.run("python3 " + shq(trayPy) + " menu " + shq(trayItem.service) + " " + shq(trayItem.menu) + " 2>/dev/null", out => {
            loading = false;
            try { layout = JSON.parse(out); } catch (e) { layout = []; }
        });
    }
    onIsOpenChanged: if (isOpen) load()

    function click(node) {
        if (node.children.length) {
            const e = Object.assign({}, expanded);
            e[node.id] = !e[node.id];
            expanded = e;
            return;
        }
        ctl.run("python3 " + shq(trayPy) + " event " + shq(trayItem.service) + " " + shq(trayItem.menu) + " " + node.id);
        ctl.popupClosed(name);
    }

    // flatten the visible tree into rows; expanded submenus are shown inline, indented
    readonly property var rows: {
        const out = [];
        const walk = (nodes, depth) => {
            for (const n of nodes) {
                if (!n.visible) continue;
                if (n.separator) {
                    if (out.length && !out[out.length - 1].sep) out.push({ sep: true, depth: depth });
                    continue;
                }
                out.push({ sep: false, node: n, depth: depth });
                if (n.children.length && expanded[n.id]) walk(n.children, depth + 1);
            }
        };
        walk(layout, 0);
        while (out.length && out[out.length - 1].sep) out.pop();
        return out;
    }

    ColumnLayout {
        width: parent.width
        spacing: 4

        // header: app icon + name
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            spacing: 10
            Kirigami.Icon {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                source: pop.trayItem ? (pop.trayItem.icon || pop.trayItem.pixmap) : ""
                fallback: pop.trayItem && pop.trayItem.pixmap ? pop.trayItem.pixmap : "application-x-executable"
            }
            Text {
                Layout.fillWidth: true
                text: pop.trayItem ? (pop.trayItem.title || pop.trayItem.tooltip || pop.trayItem.id) : ""
                elide: Text.ElideRight
                font.family: pop.th.font
                font.pixelSize: pop.th.px(14)
                font.bold: true
                color: pop.th.mauve
            }
        }

        Text {
            visible: pop.loading || (!pop.loading && pop.rows.length === 0)
            Layout.fillWidth: true
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            horizontalAlignment: Text.AlignHCenter
            text: pop.loading ? "Loading…" : "No menu"
            font.family: pop.th.font
            font.pixelSize: pop.th.px(12)
            color: pop.th.subtext1
        }

        Repeater {
            model: pop.rows
            delegate: Item {
                id: row
                required property var modelData
                readonly property var node: modelData.node
                Layout.fillWidth: true
                Layout.preferredHeight: modelData.sep ? 9 : 32

                Rectangle {
                    visible: row.modelData.sep
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8 + row.modelData.depth * 14
                    width: parent.width - x - 8
                    height: 1
                    color: pop.th.surface2
                }

                Rectangle {
                    visible: !row.modelData.sep
                    anchors.fill: parent
                    anchors.leftMargin: row.modelData.depth * 14
                    radius: Math.max(0, pop.th.radius - 3)
                    readonly property bool on: !!row.node && row.node.checked && row.node.toggle === "radio"
                    color: !row.node || !row.node.enabled ? "transparent"
                         : ma.pressed ? Qt.darker(pop.th.mauve, 1.2)
                         : ma.containsMouse ? pop.th.mauve : "transparent"
                    Behavior on color { ColorAnimation { duration: 120 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8
                        readonly property color fg: !row.node || !row.node.enabled ? pop.th.surface2
                                                   : ma.containsMouse ? pop.th.base : pop.th.text

                        Text {   // check / radio mark
                            visible: !!row.node && row.node.toggle !== ""
                            text: !row.node ? "" : row.node.toggle === "radio"
                                  ? (row.node.checked ? pop.g(0xF043E) : pop.g(0xF043D))
                                  : (row.node.checked ? pop.g(0xF0C52) : pop.g(0xF0131))
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(14)
                            color: parent.fg
                        }
                        Kirigami.Icon {
                            visible: !!row.node && row.node.icon !== "" && row.node.toggle === ""
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            source: row.node ? row.node.icon : ""
                            color: parent.fg
                        }
                        Text {
                            Layout.fillWidth: true
                            text: row.node ? row.node.label : ""
                            elide: Text.ElideRight
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(12)
                            font.bold: !!row.node && row.node.children.length > 0
                            color: parent.fg
                        }
                        Text {   // submenu chevron
                            visible: !!row.node && row.node.children.length > 0
                            text: row.node && pop.expanded[row.node.id] ? pop.g(0xF0140) : pop.g(0xF0142)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(14)
                            color: parent.fg
                        }
                    }

                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !!row.node && row.node.enabled
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.click(row.node)
                    }
                }
            }
        }
    }
}
