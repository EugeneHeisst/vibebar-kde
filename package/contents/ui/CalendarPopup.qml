import QtQuick
import QtQuick.Layouts

Popup {
    id: pop
    name: "calendar"
    contentWidth: 360

    property date now: new Date()
    property string timeFormat: "HH:mm:ss"
    property string weatherIcon: ""
    property string weatherTemp: ""
    property string weatherText: ""

    property int viewYear: now.getFullYear()
    property int viewMonth: now.getMonth()
    onVisibleChanged: if (visible) { viewYear = now.getFullYear(); viewMonth = now.getMonth(); }

    readonly property var loc: Qt.locale()
    readonly property int firstDow: 1                                // weeks start on Monday
    function shiftMonth(d) {
        let m = viewMonth + d, y = viewYear;
        while (m < 0) { m += 12; y--; }
        while (m > 11) { m -= 12; y++; }
        viewMonth = m; viewYear = y;
    }
    readonly property var cells: {
        const first = new Date(viewYear, viewMonth, 1);
        const offset = (first.getDay() - firstDow + 7) % 7;
        const res = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(viewYear, viewMonth, 1 - offset + i);
            res.push({ day: d.getDate(), inMonth: d.getMonth() === viewMonth,
                       today: d.toDateString() === now.toDateString(),
                       weekend: d.getDay() === 0 || d.getDay() === 6 });
        }
        return res;
    }

    function g(cp) { return String.fromCodePoint(cp); }

    ColumnLayout {
        width: parent.width
        spacing: 14

        // ----------------------------------------------- time + weather header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    text: Qt.formatTime(pop.now, pop.timeFormat)
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(34)
                    font.bold: true
                    color: pop.th.mauve
                }
                Text {
                    text: Qt.formatDate(pop.now, "dddd, d MMMM yyyy")
                    font.family: pop.th.font
                    font.pixelSize: pop.th.px(12)
                    color: pop.th.subtext0
                }
            }
            Rectangle {
                visible: pop.weatherTemp !== ""
                Layout.preferredHeight: 64
                Layout.preferredWidth: wRow.implicitWidth + 24
                radius: pop.th.radius
                color: pop.th.surface0
                Row {
                    id: wRow
                    anchors.centerIn: parent
                    spacing: 8
                    Text { text: pop.weatherIcon; font.family: pop.th.font; font.pixelSize: pop.th.px(28); color: pop.th.text; anchors.verticalCenter: parent.verticalCenter }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text { text: pop.weatherTemp; font.family: pop.th.font; font.pixelSize: pop.th.px(15); font.bold: true; color: pop.th.text }
                        Text { text: pop.weatherText; font.family: pop.th.font; font.pixelSize: pop.th.px(10); color: pop.th.subtext1 }
                    }
                }
            }
        }

        // ------------------------------------------------------------- month
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: calCol.implicitHeight + 24
            radius: pop.th.radius
            color: pop.th.surface0

            ColumnLayout {
                id: calCol
                x: 12
                y: 12
                width: parent.width - 24
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: pop.loc.standaloneMonthName(pop.viewMonth) + " " + pop.viewYear
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(14)
                        font.bold: true
                        color: pop.th.text
                        font.capitalization: Font.Capitalize
                    }
                    Repeater {
                        model: [[pop.g(0xF0141), -1], [pop.g(0xF0142), 1]]
                        delegate: Rectangle {
                            required property var modelData
                            width: 28; height: 28; radius: 7
                            color: navMa.containsMouse ? pop.th.surface2 : pop.th.surface1
                            Text { anchors.centerIn: parent; text: modelData[0]; font.family: pop.th.font; font.pixelSize: pop.th.px(14); color: pop.th.subtext0 }
                            MouseArea { id: navMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pop.shiftMonth(modelData[1]) }
                        }
                    }
                }

                Grid {
                    id: grid
                    Layout.fillWidth: true
                    columns: 7
                    readonly property real cw: width / 7

                    Repeater {
                        model: 7
                        delegate: Text {
                            required property int index
                            width: grid.cw
                            height: 22
                            horizontalAlignment: Text.AlignHCenter
                            text: pop.loc.dayName((pop.firstDow + index) % 7, Locale.ShortFormat).substring(0, 2)
                            font.family: pop.th.font
                            font.pixelSize: pop.th.px(11)
                            font.bold: true
                            color: pop.th.subtext1
                        }
                    }
                    Repeater {
                        model: pop.cells
                        delegate: Item {
                            required property var modelData
                            width: grid.cw
                            height: 32
                            Rectangle {
                                anchors.centerIn: parent
                                width: 30; height: 30
                                radius: 8
                                color: modelData.today ? pop.th.mauve : "transparent"
                            }
                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                font.family: pop.th.font
                                font.pixelSize: pop.th.px(12)
                                font.bold: modelData.today
                                color: modelData.today ? pop.th.base
                                     : !modelData.inMonth ? pop.th.surface2
                                     : modelData.weekend ? pop.th.peach : pop.th.text
                            }
                        }
                    }
                }
            }
            WheelHandler { onWheel: ev => pop.shiftMonth(ev.angleDelta.y > 0 ? -1 : 1) }
        }
    }
}
