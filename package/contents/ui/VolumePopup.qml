import QtQuick
import QtQuick.Layouts
import org.kde.plasma.private.volume as Vol

Popup {
    id: pop
    name: "volume"
    contentWidth: 400

    property var sinks          // Vol.SinkModel from the bar
    property var sink: null     // default sink, resolved by the bar
    readonly property real normal: Vol.PulseAudio.NormalVolume

    // peak (0..1 linear) -> 0..1 on a 60 dB scale
    function level(peak) { return peak > 0.001 ? Math.max(0, Math.min(1, 1 + 20 * Math.log(peak) / Math.LN10 / 60)) : 0; }
    function pct(v) { return Math.round(v / normal * 100); }
    function g(cp) { return String.fromCodePoint(cp); }
    function volIcon(v, muted) {
        return muted || v === 0 ? g(0xF0581) : v < 34 ? g(0xF057F) : v < 67 ? g(0xF0580) : g(0xF057E);
    }

    Vol.SourceModel { id: sources }
    Vol.SinkInputModel { id: streams }

    ColumnLayout {
        width: parent.width
        spacing: 12

        // ------------------------------------------------ header: default output
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Rectangle {
                Layout.preferredWidth: 100
                Layout.preferredHeight: 100
                radius: pop.th.radius + 2
                color: pop.th.surface0
                border.width: 2
                border.color: pop.th.mauve
                clip: true
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 4
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width - 8
                    radius: Math.max(0, parent.radius - 4)
                    height: Math.max(radius * 2, (parent.height - 8) * Math.min(1, pop.sink ? pop.sink.volume / pop.normal : 0))
                    color: pop.sink && pop.sink.muted ? pop.th.surface2 : pop.th.mauve
                    opacity: 0.9
                    Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                }
                Text {
                    anchors.centerIn: parent
                    text: pop.sink ? (pop.sink.muted ? pop.g(0xF0581) : pop.pct(pop.sink.volume) + "%") : "--"
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(24)
                    font.bold: true
                    color: pop.th.text
                    style: Text.Outline
                    styleColor: pop.th.barBg
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: pop.sink ? pop.sink.description : "No output"
                    elide: Text.ElideRight
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(15)
                    font.bold: true
                    color: pop.th.text
                }
                Text {
                    Layout.fillWidth: true
                    text: pop.sink ? pop.sink.name : ""
                    elide: Text.ElideMiddle
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(10)
                    color: pop.th.subtext1
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    spacing: 10
                    Text {
                        text: pop.sink ? pop.volIcon(pop.pct(pop.sink.volume), pop.sink.muted) : ""
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(16)
                        color: pop.th.subtext0
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (pop.sink) pop.sink.muted = !pop.sink.muted
                        }
                    }
                    SSlider {
                        th: pop.th
                        Layout.fillWidth: true
                        value: pop.sink ? pop.sink.volume / pop.normal : 0
                        dimmed: !!pop.sink && pop.sink.muted
                        onMoved: v => { if (pop.sink) pop.sink.volume = Math.round(v * pop.normal); }
                    }
                    Text {
                        text: pop.sink ? pop.pct(pop.sink.volume) + "%" : ""
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(11)
                        color: pop.th.subtext0
                        Layout.preferredWidth: 34
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }

        STabs {
            id: tabs
            th: pop.th
            Layout.fillWidth: true
            model: ["Outputs", "Inputs", "Streams"]
        }

        // ------------------------------------------------------------ outputs
        ColumnLayout {
            visible: tabs.current === 0
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: pop.sinks
                delegate: SCard {
                    required property var model
                    Layout.fillWidth: true
                    th: pop.th
                    active: model.Default
                    icon: model.Name.indexOf("bluez") === 0 ? pop.g(0xF02CB) : model.Name.indexOf("hdmi") !== -1 ? pop.g(0xF0379) : pop.g(0xF04C3)
                    title: model.Description
                    subtitle: model.Default ? "Active default" : model.Name
                    trailing: model.Default ? "" : pop.pct(model.Volume) + "%"
                    showExtra: !model.Default
                    onClicked: model.PulseObject.default = true
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text {
                            text: pop.volIcon(pop.pct(model.Volume), model.Muted)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(14)
                            color: pop.th.subtext0
                            MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: model.PulseObject.muted = !model.Muted }
                        }
                        SSlider {
                            th: pop.th
                            Layout.fillWidth: true
                            value: model.Volume / pop.normal
                            dimmed: model.Muted
                            onMoved: v => model.PulseObject.volume = Math.round(v * pop.normal)
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------- inputs
        ColumnLayout {
            visible: tabs.current === 1
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: sources
                delegate: SCard {
                    required property var model
                    Layout.fillWidth: true
                    th: pop.th
                    active: model.Default
                    icon: model.Muted ? pop.g(0xF036D) : pop.g(0xF036C)
                    title: model.Description
                    subtitle: model.Default ? "Active default" : model.Name
                    trailing: pop.pct(model.Volume) + "%"
                    onClicked: model.PulseObject.default = true
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text {
                            text: model.Muted ? pop.g(0xF036D) : pop.g(0xF036C)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(14)
                            color: model.Default ? pop.th.base : pop.th.subtext0
                            MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: model.PulseObject.muted = !model.Muted }
                        }
                        SSlider {
                            th: pop.th
                            Layout.fillWidth: true
                            value: model.Volume / pop.normal
                            dimmed: model.Muted
                            accent: model.Default ? pop.th.base : pop.th.mauve
                            onMoved: v => model.PulseObject.volume = Math.round(v * pop.normal)
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------ streams
        ColumnLayout {
            visible: tabs.current === 2
            Layout.fillWidth: true
            spacing: 8
            Text {
                visible: streams.count === 0
                Layout.fillWidth: true
                Layout.topMargin: 10
                Layout.bottomMargin: 10
                horizontalAlignment: Text.AlignHCenter
                text: "Nothing is playing"
                font.family: pop.th.font
                font.pixelSize: pop.th.px(12)
                color: pop.th.subtext1
            }
            Repeater {
                model: streams
                delegate: SCard {
                    required property var model
                    Layout.fillWidth: true
                    visible: !model.VirtualStream
                    th: pop.th
                    clickable: false
                    icon: pop.g(0xF0387)
                    title: (model.Client && model.Client.name) ? model.Client.name : (model.Properties["application.name"] || "Application")
                    subtitle: model.Name
                    trailing: pop.pct(model.Volume) + "%"
                    // live peak meter only while the Streams tab is on screen
                    Vol.VolumeMonitor {
                        id: mon
                        target: pop.visible && tabs.current === 2 ? model.PulseObject : null
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text {
                            text: pop.volIcon(pop.pct(model.Volume), model.Muted)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(14)
                            color: model.Muted ? Qt.darker(pop.th.subtext0, 1.35) : pop.th.subtext0
                            Behavior on color { ColorAnimation { duration: 180 } }
                            MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: model.PulseObject.muted = !model.Muted }
                        }
                        SSlider {
                            th: pop.th
                            Layout.fillWidth: true
                            value: model.Volume / pop.normal
                            dimmed: model.Muted
                            dimmedAccent: Qt.darker(pop.th.mauve, 1.35)
                            level: mon.target ? pop.level(mon.volume) : 0
                            onMoved: v => model.PulseObject.volume = Math.round(v * pop.normal)
                        }
                    }
                }
            }
        }
    }
}
