import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Popup {
    id: pop
    name: "system"
    contentWidth: 400
    contentTopInset: 26
    headerActionGlyph: g(0xF0493)
    headerActionText: "Настройки бара"
    onHeaderActionTriggered: ctl.openBarSettings()

    property int cpu: 0
    property int mem: 0
    property int batLevel: -1
    property bool batCharging: false

    property string userName: ""
    property string login: ""
    property string osName: ""
    property string uptime: ""
    property string memText: ""
    property int swap: 0
    property string swapText: ""
    property int disk: 0
    property string diskText: ""
    property int temp: 0
    property string profile: ""
    property var profiles: []
    property string confirm: ""        // action id awaiting a second click

    function g(cp) { return String.fromCodePoint(cp); }
    function gib(kb) { return (kb / 1048576).toFixed(1); }

    readonly property string infoCmd:
        "getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1; echo \"$USER\"; . /etc/os-release; echo \"$PRETTY_NAME\"; " +
        "cut -d' ' -f1 /proc/uptime; grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree):' /proc/meminfo | tr -s ' ' | cut -d' ' -f2 | paste -sd' '; " +
        "df -k --output=size,used / | tail -n1; " +
        "for h in /sys/class/hwmon/hwmon*; do [ \"$(cat $h/name)\" = k10temp ] || [ \"$(cat $h/name)\" = coretemp ] && cat $h/temp1_input && break; done; " +
        "powerprofilesctl get 2>/dev/null; powerprofilesctl list 2>/dev/null | grep -oE '^[* ] +[a-z-]+:' | tr -d '*: ' | paste -sd' '"

    function refresh() {
        ctl.run(infoCmd, out => {
            const l = out.split("\n");
            userName = l[0] || l[1];
            login = l[1];
            osName = l[2];
            const up = Math.floor(parseFloat(l[3]) || 0), d = Math.floor(up / 86400), h = Math.floor(up % 86400 / 3600), m = Math.floor(up % 3600 / 60);
            uptime = "up " + (d ? d + "d " : "") + (h ? h + "h " : "") + m + "m";
            const mm = (l[4] || "").split(" ").map(Number);   // total avail swapTotal swapFree
            if (mm.length >= 4) {
                memText = gib(mm[0] - mm[1]) + " / " + gib(mm[0]) + " GiB";
                swap = mm[2] > 0 ? Math.round(100 * (mm[2] - mm[3]) / mm[2]) : 0;
                swapText = gib(mm[2] - mm[3]) + " / " + gib(mm[2]) + " GiB";
            }
            const dk = (l[5] || "").trim().split(/\s+/).map(Number);
            if (dk.length === 2) { disk = Math.round(100 * dk[1] / dk[0]); diskText = gib(dk[1]) + " / " + gib(dk[0]) + " GiB"; }
            temp = Math.round((parseInt(l[6]) || 0) / 1000);
            profile = l[7] || "";
            profiles = (l[8] || "").split(" ").filter(s => s !== "").reverse();
        });
    }
    Timer { interval: 2000; repeat: true; running: pop.visible; triggeredOnStart: true; onTriggered: pop.refresh() }
    onVisibleChanged: confirm = ""
    Timer { id: confirmTimer; interval: 3000; onTriggered: pop.confirm = "" }

    function act(id, cmd, needsConfirm) {
        if (needsConfirm && confirm !== id) { confirm = id; confirmTimer.restart(); return; }
        confirm = "";
        ctl.popupClosed(name);
        ctl.run(cmd);
    }

    component StatRow: ColumnLayout {
        id: sr
        property string icon: ""
        property string label: ""
        property string value: ""
        property real frac: 0
        Layout.fillWidth: true
        spacing: 5
        RowLayout {
            Layout.fillWidth: true
            Text { text: sr.icon; font.family: pop.th.font; font.pixelSize: pop.th.px(14); color: pop.th.mauve; Layout.preferredWidth: 20 }
            Text { text: sr.label; font.family: pop.th.font; font.pixelSize: pop.th.px(12); font.bold: true; color: pop.th.text; Layout.fillWidth: true }
            Text { text: sr.value; font.family: pop.th.font; font.pixelSize: pop.th.px(11); color: pop.th.subtext0 }
        }
        Rectangle {
            Layout.fillWidth: true
            height: 8
            radius: 4
            color: pop.th.surface2
            Rectangle {
                height: parent.height
                radius: 4
                width: Math.max(height, parent.width * Math.min(1, sr.frac))
                color: sr.frac > 0.85 ? pop.th.red : pop.th.mauve
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }

    component ActButton: Rectangle {
        id: ab
        property string icon: ""
        property string label: ""
        property string actId: ""
        property bool danger: false
        signal clicked()
        readonly property bool armed: pop.confirm === actId
        Layout.fillWidth: true
        height: 58
        radius: pop.th.radius
        readonly property color bgc: armed ? pop.th.red : pop.th.surface0
        color: abMa.pressed ? Qt.darker(bgc, 1.2) : (abMa.containsMouse ? Qt.lighter(bgc, armed ? 1.05 : 1.4) : bgc)
        Behavior on color { ColorAnimation { duration: 180 } }
        Column {
            anchors.centerIn: parent
            spacing: 3
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: ab.icon; font.family: pop.th.font; font.pixelSize: pop.th.px(18); color: ab.armed ? pop.th.base : (ab.danger ? pop.th.red : pop.th.text) }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: ab.armed ? "Sure?" : ab.label; font.family: pop.th.font; font.pixelSize: pop.th.px(10); font.bold: true; color: ab.armed ? pop.th.base : pop.th.subtext0 }
        }
        MouseArea { id: abMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ab.clicked() }
    }

    ColumnLayout {
        width: parent.width
        spacing: 12

        // --------------------------------------------------------- user card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 76
            radius: pop.th.radius
            color: pop.th.surface0
            RowLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12
                Rectangle {
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 52
                    radius: 26
                    color: pop.th.mauve
                    clip: true
                    Kirigami.ShadowedImage {
                        id: avatar
                        anchors.fill: parent
                        radius: 26
                        color: "transparent"
                        source: pop.login ? "file:///var/lib/AccountsService/icons/" + pop.login : ""
                        fillMode: Image.PreserveAspectCrop
                    }
                    Text {
                        visible: avatar.status !== Image.Ready
                        anchors.centerIn: parent
                        text: pop.g(0xF0004)
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(24)
                        color: pop.th.base
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: pop.userName; font.family: pop.th.font; font.pixelSize: pop.th.px(15); font.bold: true; color: pop.th.text }
                    Text { text: pop.osName + "  ·  " + pop.uptime; font.family: pop.th.font; font.pixelSize: pop.th.px(10); color: pop.th.subtext1 }
                }
                Rectangle {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    radius: 8
                    readonly property bool armed: pop.confirm === "logout"
                    color: armed ? pop.th.red : (loMa.containsMouse ? pop.th.surface2 : pop.th.surface1)
                    Text { anchors.centerIn: parent; text: pop.g(0xF0343); font.family: pop.th.font; font.pixelSize: pop.th.px(16); color: parent.armed ? pop.th.base : pop.th.subtext0 }
                    MouseArea {
                        id: loMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.act("logout", "qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout", true)
                    }
                }
            }
        }

        // ------------------------------------------------------------- stats
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: stats.implicitHeight + 24
            radius: pop.th.radius
            color: pop.th.surface0
            ColumnLayout {
                id: stats
                x: 12
                y: 12
                width: parent.width - 24
                spacing: 10
                StatRow { icon: pop.g(0xF4BC); label: "CPU"; value: pop.cpu + "%" + (pop.temp > 0 ? "  ·  " + pop.temp + "°C" : ""); frac: pop.cpu / 100 }
                StatRow { icon: pop.g(0xF035B); label: "Memory"; value: pop.memText || (pop.mem + "%"); frac: pop.mem / 100 }
                StatRow { visible: pop.swapText !== "" && pop.swapText.indexOf("/ 0.0") === -1; icon: pop.g(0xF04CD); label: "Swap"; value: pop.swapText; frac: pop.swap / 100 }
                StatRow { icon: pop.g(0xF02CA); label: "Disk /"; value: pop.diskText; frac: pop.disk / 100 }
                StatRow {
                    visible: pop.batLevel >= 0
                    icon: pop.batCharging ? pop.g(0xF0084) : pop.g(0xF0079)
                    label: "Battery"
                    value: pop.batLevel + "%" + (pop.batCharging ? " · charging" : "")
                    frac: pop.batLevel / 100
                }
            }
        }

        // ---------------------------------------------------- power profiles
        RowLayout {
            visible: pop.profiles.length > 0
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: pop.profiles
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool cur: pop.profile === modelData
                    Layout.fillWidth: true
                    height: 32
                    radius: Math.max(0, pop.th.radius - 2)
                    color: cur ? pop.th.mauve : (ppMa.containsMouse ? pop.th.surface2 : pop.th.surface1)
                    Behavior on color { ColorAnimation { duration: 180 } }
                    Text {
                        anchors.centerIn: parent
                        text: (modelData === "performance" ? pop.g(0xF04C5) : modelData === "power-saver" ? pop.g(0xF032A) : pop.g(0xF05D1))
                              + " " + (modelData === "power-saver" ? "Saver" : modelData.charAt(0).toUpperCase() + modelData.slice(1))
                        font.family: pop.th.font
                        font.pixelSize: pop.th.px(11)
                        font.bold: true
                        color: parent.cur ? pop.th.base : pop.th.subtext0
                    }
                    MouseArea {
                        id: ppMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ctl.run("powerprofilesctl set " + modelData, () => pop.refresh())
                    }
                }
            }
        }

        // ------------------------------------------------------ power actions
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ActButton { actId: "lock"; icon: pop.g(0xF033E); label: "Lock"; onClicked: pop.act(actId, "loginctl lock-session", false) }
            ActButton { actId: "suspend"; icon: pop.g(0xF04B2); label: "Sleep"; onClicked: pop.act(actId, "systemctl suspend", true) }
            ActButton { actId: "reboot"; icon: pop.g(0xF0709); label: "Reboot"; danger: true; onClicked: pop.act(actId, "qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logoutAndReboot", true) }
            ActButton { actId: "shutdown"; icon: pop.g(0xF0425); label: "Power off"; danger: true; onClicked: pop.act(actId, "qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logoutAndShutdown", true) }
        }
    }
}
