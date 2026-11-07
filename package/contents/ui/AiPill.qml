import QtQuick

// One entry point, independent of the number of available AI providers.
Pill {
    id: pill
    property var ctl
    property var popup

    icon: ctl.g(0xF061A) // chip
    active: ctl.shown("ai")
    onClicked: {
        popup.visualParent = pill;
        ctl.togglePopup("ai");
    }
}
