import QtQuick
import QtQuick.Controls as Controls
import org.kde.plasma.core as PlasmaCore

// Serpantinum-style popout: frameless Plasma dialog anchored under a bar item,
// with our own rounded frame and a slide-down + fade-in animation.
// Only one popout is open at a time: visibility is driven by ctl.openPopup.
PlasmaCore.Dialog {
    id: dlg

    property var ctl                 // bar root (openPopup / popupClosed)
    property var th
    property string name
    property int contentWidth: 380
    property int contentTopInset: 0
    property string headerActionGlyph: ""
    property string headerActionText: ""
    signal headerActionTriggered()
    default property alias content: body.data
    readonly property bool isOpen: ctl.openPopup === name
    property bool pinnable: true
    readonly property bool pinned: ctl.isPinned(name)

    // pinned: critical-notification layer, so a focused fullscreen window does not cover it
    type: pinned ? PlasmaCore.Dialog.CriticalNotification : PlasmaCore.Dialog.PopupMenu
    location: PlasmaCore.Types.TopEdge
    backgroundHints: PlasmaCore.Dialog.NoBackground
    property bool keepOpen: false    // e.g. while Spotify starts in the background and grabs focus
    hideOnWindowDeactivate: !keepOpen && !pinned
    flags: Qt.WindowStaysOnTopHint
    visible: isOpen || pinned

    onVisibleChanged: {
        if (visible) {
            frame.shown = false;
            showAnim.restart();
        } else {
            if (pinned) ctl.setPinned(name, false);
            if (isOpen) ctl.popupClosed(name);
        }
    }

    mainItem: Item {
        width: dlg.contentWidth + 12
        height: frame.height + 12
        Keys.onEscapePressed: { dlg.ctl.setPinned(dlg.name, false); dlg.ctl.popupClosed(dlg.name); }

        Rectangle {
            id: frame
            property bool shown: false
            x: 6
            y: shown ? 6 : -4
            width: dlg.contentWidth
            height: body.height + 32 + dlg.contentTopInset
            radius: dlg.th.radius + 4
            color: dlg.th.barBg
            border.width: 1
            border.color: dlg.th.surface2
            opacity: shown ? 1 : 0
            Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

            Item {
                id: body
                x: 16
                y: 16 + dlg.contentTopInset
                width: parent.width - 32
                height: childrenRect.height
            }

            Rectangle {
                visible: dlg.headerActionGlyph !== ""
                z: 20
                x: frame.width - width - 12
                y: 16
                width: 26; height: 22
                radius: Math.max(0, dlg.th.radius - 4)
                color: desktopMa.pressed ? dlg.th.surface2 : desktopMa.containsMouse ? dlg.th.surface1 : "transparent"
                opacity: desktopMa.containsMouse ? 1 : 0.65
                Behavior on opacity { NumberAnimation { duration: 160 } }
                Behavior on color { ColorAnimation { duration: 160 } }
                Text {
                    anchors.centerIn: parent
                    text: dlg.headerActionGlyph
                    font.family: dlg.th.font
                    font.pixelSize: dlg.th.px(14)
                    color: desktopMa.containsMouse ? dlg.th.text : dlg.th.subtext0
                    Behavior on color { ColorAnimation { duration: 160 } }
                }
                MouseArea {
                    id: desktopMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: dlg.headerActionTriggered()
                    Controls.ToolTip.visible: containsMouse
                    Controls.ToolTip.text: dlg.headerActionText
                    Controls.ToolTip.delay: 500
                }
            }

            // pin (top-left corner, mirrors MusicPopup's Spotify button): keeps this popout open
            Rectangle {
                id: pinBtn
                visible: dlg.pinnable
                z: 20
                x: body.x - 4
                y: 16
                width: 26; height: 22
                radius: Math.max(0, dlg.th.radius - 4)
                color: pinMa.containsMouse ? dlg.th.surface1 : "transparent"
                opacity: dlg.pinned || pinMa.containsMouse ? 1 : 0.45
                Behavior on opacity { NumberAnimation { duration: 160 } }
                Behavior on color { ColorAnimation { duration: 160 } }
                Text {
                    anchors.centerIn: parent
                    text: String.fromCodePoint(dlg.pinned ? 0xF0403 : 0xF0931)   // pin / pin-outline
                    rotation: dlg.pinned ? 0 : 45
                    Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    font.family: dlg.th.font
                    font.pixelSize: dlg.th.px(13)
                    color: dlg.pinned ? dlg.th.mauve : (pinMa.containsMouse ? dlg.th.text : dlg.th.subtext0)
                }
                MouseArea {
                    id: pinMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const on = !dlg.pinned;
                        dlg.ctl.setPinned(dlg.name, on);
                        if (on && !dlg.isOpen) dlg.ctl.openPopup = dlg.name;
                    }
                }
            }
        }
        Timer { id: showAnim; interval: 16; onTriggered: frame.shown = true }
    }
}
