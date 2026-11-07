import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt

Popup {
    id: pop
    name: "network"
    contentWidth: 400

    property alias tab: tabs.current
    function g(cp) { return String.fromCodePoint(cp); }

    // ------------------------------------------------------------- network
    PlasmaNM.NetworkModel { id: nmModel }
    PlasmaNM.AppletProxyModel { id: nmProxy; sourceModel: nmModel }
    PlasmaNM.Handler { id: nmHandler }
    PlasmaNM.EnabledConnections { id: nmEnabled }
    property string askPasswordFor: ""     // ItemUniqueName of the wifi row showing a password field

    function netIcon(type, signal) {
        if (type === PlasmaNM.Enums.Wireless)
            return signal > 66 ? g(0xF0928) : signal > 33 ? g(0xF0925) : g(0xF091F);
        if (type === PlasmaNM.Enums.Vpn) return g(0xF0582);
        if (type === PlasmaNM.Enums.Wired) return g(0xF0200);
        return g(0xF0318);
    }
    function netState(m) {
        if (m.ConnectionState === PlasmaNM.Enums.Activated) return "Connected";
        if (m.ConnectionState === PlasmaNM.Enums.Activating) return "Connecting…";
        if (m.ConnectionState === PlasmaNM.Enums.Deactivating) return "Disconnecting…";
        if (m.Type === PlasmaNM.Enums.Wireless)
            return (m.Uuid ? "Saved" : (m.SecurityType === PlasmaNM.Enums.NoneSecurity ? "Open" : "Secured")) + " · " + m.Signal + "%";
        return m.Uuid ? "Available" : "";
    }
    function netClick(m) {
        if (m.ConnectionState === PlasmaNM.Enums.Activated || m.ConnectionState === PlasmaNM.Enums.Activating) {
            nmHandler.deactivateConnection(m.ConnectionPath, m.DevicePath);
        } else if (m.Uuid) {
            nmHandler.activateConnection(m.ConnectionPath, m.DevicePath, m.SpecificPath);
        } else if (m.Type === PlasmaNM.Enums.Wireless && m.SecurityType !== PlasmaNM.Enums.NoneSecurity) {
            askPasswordFor = askPasswordFor === m.ItemUniqueName ? "" : m.ItemUniqueName;
        } else {
            nmHandler.addAndActivateConnection(m.DevicePath, m.SpecificPath, "");
        }
    }

    // ----------------------------------------------------------- bluetooth
    BluezQt.DevicesModel { id: btModel }
    readonly property var adapter: BluezQt.Manager.usableAdapter
    readonly property bool btPowered: !!adapter && adapter.powered

    function btIcon(icon) {
        if (icon.indexOf("headphone") !== -1 || icon.indexOf("headset") !== -1) return g(0xF02CB);
        if (icon.indexOf("gaming") !== -1) return g(0xF0297);
        if (icon.indexOf("keyboard") !== -1) return g(0xF030C);
        if (icon.indexOf("mouse") !== -1) return g(0xF037D);
        if (icon.indexOf("phone") !== -1) return g(0xF011C);
        if (icon.indexOf("audio") !== -1) return g(0xF04C3);
        return g(0xF00AF);
    }
    function btClick(m) {
        if (m.Connected) m.Device.disconnectFromDevice();
        else if (m.Paired) m.Device.connectToDevice();
        else { m.Device.trusted = true; m.Device.pair(); }
    }

    // Small toggle/action chip used in the headers
    component Chip: Rectangle {
        id: chip
        property string icon: ""
        property string label: ""
        property bool on: false
        signal clicked()
        height: 30
        width: chipRow.implicitWidth + 22
        radius: Math.max(0, pop.th.radius - 2)
        color: chipMa.containsMouse ? Qt.darker(bgc, 1.14) : bgc
        readonly property color bgc: on ? pop.th.mauve : pop.th.surface1
        Behavior on color { ColorAnimation { duration: 180 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Text { text: chip.icon; font.family: pop.th.font; font.pixelSize: pop.th.px(14); color: chip.on ? pop.th.base : pop.th.subtext0; anchors.verticalCenter: parent.verticalCenter }
            Text { text: chip.label; font.family: pop.th.font; font.pixelSize: pop.th.px(11); font.bold: true; color: chip.on ? pop.th.base : pop.th.subtext0; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
    }

    ColumnLayout {
        width: parent.width
        spacing: 12

        STabs {
            id: tabs
            th: pop.th
            Layout.fillWidth: true
            model: ["Network", "Bluetooth"]
        }

        // ================================================================ network
        ColumnLayout {
            visible: tabs.current === 0
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: "Connections"
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(14)
                    font.bold: true
                    color: pop.th.mauve
                }
                Chip {
                    visible: nmEnabled.wirelessHwEnabled
                    icon: pop.g(0xF05A9)
                    label: nmEnabled.wirelessEnabled ? "Wi-Fi on" : "Wi-Fi off"
                    on: nmEnabled.wirelessEnabled
                    onClicked: nmHandler.enableWireless(!nmEnabled.wirelessEnabled)
                }
                Chip {
                    visible: nmEnabled.wirelessEnabled && nmEnabled.wirelessHwEnabled
                    icon: pop.g(0xF0450)
                    label: "Scan"
                    onClicked: nmHandler.requestScan()
                }
            }

            QQC.ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(netCol.implicitHeight, 380)
                contentWidth: availableWidth
                QQC.ScrollBar.horizontal.policy: QQC.ScrollBar.AlwaysOff
                ColumnLayout {
                    id: netCol
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: nmProxy
                        delegate: SCard {
                            required property var model
                            Layout.fillWidth: true
                            th: pop.th
                            active: model.ConnectionState === PlasmaNM.Enums.Activated
                            icon: pop.netIcon(model.Type, model.Signal)
                            title: model.Name
                            subtitle: pop.netState(model)
                            onClicked: pop.netClick(model)
                            RowLayout {
                                visible: pop.askPasswordFor === model.ItemUniqueName
                                Layout.fillWidth: true
                                spacing: 6
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 30
                                    radius: Math.max(0, pop.th.radius - 2)
                                    color: pop.th.surface1
                                    TextInput {
                                        id: pass
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        verticalAlignment: TextInput.AlignVCenter
                                        echoMode: TextInput.Password
                                        font.family: pop.th.font
                                        font.pixelSize: pop.th.px(12)
                                        color: pop.th.text
                                        focus: parent.parent.visible
                                        onAccepted: { nmHandler.addAndActivateConnection(model.DevicePath, model.SpecificPath, text); text = ""; pop.askPasswordFor = ""; }
                                    }
                                    Text {
                                        visible: pass.text === ""
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: 10
                                        text: "Password"
                                        font.family: pop.th.font
                                        font.pixelSize: pop.th.px(12)
                                        color: pop.th.subtext1
                                    }
                                }
                                Chip {
                                    icon: pop.g(0xF0133)
                                    label: "Join"
                                    on: true
                                    onClicked: pass.accepted()
                                }
                            }
                        }
                    }
                }
            }
        }

        // ============================================================== bluetooth
        ColumnLayout {
            visible: tabs.current === 1
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: pop.adapter ? pop.adapter.name : "No adapter"
                    elide: Text.ElideRight
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(14)
                    font.bold: true
                    color: pop.th.mauve
                }
                Chip {
                    visible: !!pop.adapter
                    icon: pop.btPowered ? pop.g(0xF00AF) : pop.g(0xF00B2)
                    label: pop.btPowered ? "On" : "Off"
                    on: pop.btPowered
                    onClicked: pop.adapter.powered = !pop.adapter.powered
                }
                Chip {
                    visible: pop.btPowered
                    icon: pop.g(0xF0450)
                    label: pop.adapter && pop.adapter.discovering ? "Stop" : "Scan"
                    on: !!pop.adapter && pop.adapter.discovering
                    onClicked: pop.adapter.discovering ? pop.adapter.stopDiscovery() : pop.adapter.startDiscovery()
                }
            }

            QQC.ScrollView {
                visible: pop.btPowered
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(btCol.implicitHeight, 380)
                contentWidth: availableWidth
                QQC.ScrollBar.horizontal.policy: QQC.ScrollBar.AlwaysOff
                ColumnLayout {
                    id: btCol
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: btModel
                        delegate: SCard {
                            required property var model
                            Layout.fillWidth: true
                            visible: model.Paired || (pop.adapter && pop.adapter.discovering && model.Name !== "")
                            th: pop.th
                            active: model.Connected
                            icon: pop.btIcon(model.Icon || "")
                            title: model.Name
                            subtitle: model.Connected ? "Connected" : (model.Paired ? "Paired" : "Available — click to pair")
                            trailing: model.Battery ? model.Battery.percentage + "%" : ""
                            onClicked: pop.btClick(model)
                        }
                    }
                }
            }

            Text {
                visible: !pop.btPowered
                Layout.fillWidth: true
                Layout.topMargin: 10
                Layout.bottomMargin: 10
                horizontalAlignment: Text.AlignHCenter
                text: "Bluetooth is off"
                font.family: pop.th.font
                font.pixelSize: pop.th.px(12)
                color: pop.th.subtext1
            }
        }
    }
}
