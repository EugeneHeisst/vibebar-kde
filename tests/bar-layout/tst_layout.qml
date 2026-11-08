import QtQuick
import QtTest
import "../../package/contents/ui" as Bar

Item {
    id: panel
    width: 1280; height: 80
    property int gap: 12
    property int trayWidth: 30
    QtObject {
        id: ctl
        property string openPopup: ""
        function g(cp) { return String.fromCodePoint(cp); }
        function shown(n) { return openPopup===n; }
        function togglePopup(n) { openPopup=n; }
    }
    QtObject { id: fakePopup; property var visualParent }
    QtObject {
        id: theme
        property int radius:10
        property color mauve:"#aaaaac"
        property color surface1:"#292a2f"
        property color subtext0:"#d4d5dd"
        property color base:"#0d0e13"
        function px(n) { return n; }
    }
    Rectangle { id:clock; anchors.centerIn:parent; width:240; height:34 }
    Bar.SideGroup {
        id:left; x:6; height:panel.height
        width:Math.max(0,clock.x-panel.gap-6)
        Rectangle { id:workspaces; width:160; height:30 }
        Rectangle { id:music; width:420; height:30 }
    }
    Bar.SideGroup {
        id:right; anchors.right:parent.right; anchors.rightMargin:6; height:panel.height
        width:Math.max(0,panel.width-clock.x-clock.width-panel.gap-6)
        alignRight:true
        Rectangle { id:tray; width:panel.trayWidth; height:30 }
        Bar.AiPill { id:ai; ctl:ctl; th:theme; popup:fakePopup }
        Rectangle { id:volume; width:270; height:30 }
        Rectangle { id:system; width:210; height:30 }
    }
    TestCase {
        name:"VibebarCenteredClock";when:windowShown
        function bounds(item) { return item.mapToItem(panel,Qt.rect(0,0,item.width,item.height)); }
        function clearClock() {
            const l=bounds(music), r=bounds(tray);
            verify(l.x+l.width<=clock.x-panel.gap+0.01,"Left modules cross clock gap");
            verify(r.x>=clock.x+clock.width+panel.gap-0.01,"Right modules cross clock gap");
            verify(bounds(workspaces).x>=5.99);
            verify(bounds(system).x+bounds(system).width<=panel.width-5.99);
            compare(clock.x+clock.width/2,panel.width/2);
        }
        function test_narrow_screen_expanded_tray_and_live_gap() {
            for(const width of [1920,1280,1024,800]) {
                panel.width=width;
                for(const gap of [0,12,40]) {
                    panel.gap=gap;
                    for(const expanded of [30,340]) {
                        panel.trayWidth=expanded;wait(30);clearClock();
                        verify(left.contentScale<=1);verify(right.contentScale<=1);
                        verify(left.contentScale>0);verify(right.contentScale>0);
                    }
                }
            }
        }
        function test_scaled_ai_module_is_clickable() {
            panel.width=1280;panel.gap=24;panel.trayWidth=340;wait(750);
            verify(right.contentScale<1);
            mouseClick(ai,ai.width/2,ai.height/2);
            compare(ctl.openPopup,"ai");compare(fakePopup.visualParent,ai);clearClock();
        }
    }
}
