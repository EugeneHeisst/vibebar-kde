import QtQuick

// Wi-Fi + Bluetooth in one pill. Both open the shared network popout on their own tab;
// the icon of the tab that is open right now is filled like the popout's active tab.
Rectangle {
    id: pill

    property var th
    property var ctl                  // root: openPopup, togglePopup, g(), net/bt state
    property var popup                // NetworkPopup (tab: 0 = network, 1 = bluetooth)
    property int appearDelay: 0
    property bool shown: false

    readonly property bool popupOpen: ctl.shown("network")
    readonly property int openTab: popupOpen ? popup.tab : -1

    function openTabOf(t) {
        popup.visualParent = pill;
        if (popupOpen && popup.tab !== t) { popup.tab = t; return; }   // just switch tabs
        // the click on the other icon closed the popout (focus loss) a moment ago: reopen on its tab
        const justClosed = ctl.lastClosed === "network" && Date.now() - ctl.lastClosedAt < 350;
        if (justClosed && popup.tab !== t) { popup.tab = t; ctl.openPopup = "network"; return; }
        popup.tab = t;
        ctl.togglePopup("network");
    }

    height: 30
    radius: Math.max(0, th.radius - 2)
    implicitWidth: row.implicitWidth + 6
    width: implicitWidth
    color: th.surface1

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
        spacing: 3

        Repeater {
            model: [
                {   // network
                    icon: ctl.netType !== "" ? 0xF05A9 : 0xF05AA,     // always the wifi glyph (wifi-off when offline)
                    on: ctl.netType !== ""
                },
                {   // bluetooth
                    icon: !ctl.btOn ? 0xF00B2 : (ctl.btDevice ? 0xF00B1 : 0xF00AF),
                    on: ctl.btDevice !== ""
                }
            ]
            delegate: Rectangle {
                id: chip
                required property var modelData
                required property int index
                readonly property bool selected: pill.openTab === index

                width: 32
                height: 24
                radius: Math.max(0, pill.th.radius - 4)
                // same look as the popout's tab bar: the open tab is filled with the accent
                color: {
                    const c = selected ? pill.th.mauve : "transparent";
                    if (!ma.containsMouse) return c;
                    return selected ? Qt.darker(c, ma.pressed ? 1.28 : 1.14) : pill.th.surface2;
                }
                Behavior on color { ColorAnimation { duration: 220 } }

                Text {
                    anchors.centerIn: parent
                    text: pill.ctl.g(chip.modelData.icon)
                    font.family: pill.th.font
                    font.pixelSize: pill.th.px(15)
                    color: chip.selected ? pill.th.base : (chip.modelData.on ? pill.th.text : pill.th.subtext1)
                    Behavior on color { ColorAnimation { duration: 180 } }
                }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pill.openTabOf(chip.index)
                }
            }
        }
    }
}
