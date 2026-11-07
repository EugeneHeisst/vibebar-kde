import QtQuick

// Flat rounded slider, value 0..1. Emits moved(v) while dragging / clicking / scrolling.
Item {
    id: s

    property var th
    property real value: 0
    property color accent: th.mauve
    property bool dimmed: false
    property color dimmedAccent: th.subtext1
    property real level: 0          // live audio activity 0..1 (0 = silent)
    property real act: 0            // smoothed level -> meter width inside the fill
    property real peak: 0           // peak-hold tick, falls back slowly
    property int peakHold: 0
    signal moved(real v)

    Timer {
        interval: 40
        repeat: true
        running: s.visible && (s.level > 0.001 || s.act > 0.004 || s.peak > 0.004)
        onTriggered: {
            const k = s.level > s.act ? 0.7 : 0.3;     // snappy attack, quick release -> jumps
            s.act += (s.level - s.act) * k;
            if (s.act < 0.004 && s.level <= 0.001) s.act = 0;
            if (s.act >= s.peak) { s.peak = s.act; s.peakHold = 12; }
            else if (s.peakHold > 0) s.peakHold--;
            else s.peak = Math.max(s.act, s.peak - 0.02);
        }
    }

    implicitHeight: 14
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: s.th.surface2
    }
    Rectangle {
        height: parent.height
        width: Math.max(height, parent.width * Math.max(0, Math.min(1, s.value)))
        radius: height / 2
        color: s.dimmed ? s.dimmedAccent : s.accent
        Behavior on width { enabled: !ma.pressed; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 180 } }

        // horizontal level meter inside the fill: jumps between 0 and the current volume
        Item {
            id: meter
            anchors.fill: parent
            anchors.margins: 3
            visible: s.peak > 0.005
            Rectangle {
                height: parent.height
                width: Math.max(height, parent.width * Math.min(1, s.act))
                radius: height / 2
                color: s.th.base
                opacity: 0.4
                visible: s.act > 0.005
            }
            Rectangle {
                x: Math.max(0, (meter.width - width) * Math.min(1, s.peak))
                width: 2
                height: parent.height
                radius: 1
                color: s.th.base
                opacity: 0.6 * Math.min(1, s.peak * 4)
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.margins: -4
        cursorShape: Qt.PointingHandCursor
        function upd(mx) { s.moved(Math.max(0, Math.min(1, (mx - 4) / s.width))); }
        onPressed: mouse => upd(mouse.x)
        onPositionChanged: mouse => { if (pressed) upd(mouse.x); }
        onWheel: wheel => s.moved(Math.max(0, Math.min(1, s.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))))
    }
}
