import QtQuick
import QtQuick.Window
import QtTest
import "../../package/contents/ui" as Bar

Item {
    width: 1280; height: 80
    QtObject {
        id: ctl
        property string openPopup: ""
        property var aiProviders: [
            {key:"codex",label:"Codex",desktopEntry:"",desktopCommand:""},
            {key:"claude",label:"Claude",desktopEntry:"",desktopCommand:""}
        ]
        function g(cp) { return String.fromCodePoint(cp); }
        function shown(n) { return openPopup === n; }
        function isPinned(n) { return false; }
        function setPinned(n, on) { }
        function popupClosed(n) { openPopup = ""; }
        function togglePopup(n) { openPopup = openPopup === n ? "" : n; }
        function shq(s) { return s; }
        function run(cmd, callback) { if (callback) Qt.callLater(() => callback('{"agents":[]}')); }
    }
    QtObject {
        id: theme
        property string font: "Iosevka Nerd Font"
        property int radius: 10
        property color barBg: "#1e1f25"
        property color base: "#0d0e13"
        property color text: "#e3e2e9"
        property color subtext0: "#d4d5dd"
        property color subtext1: "#b4b5bf"
        property color surface0: "#1e1f25"
        property color surface1: "#292a2f"
        property color surface2: "#34343a"
        property color mauve: "#aaaaac"
        property color red: "#ffb4ab"
        function px(n) { return n >= 24 ? n : Math.round(n * (n < 16 ? 1.3 : 1.1)); }
    }
    Bar.AiPill { id: pill; x:1100; y:0; ctl:ctl; th:theme; popup:popup }
    Bar.AiPopup { id:popup; ctl:ctl; th:theme; visualParent:pill; ai:({}) }
    Component {
        id: fakeTerminal
        Item {
            property bool inputActive: false
            property bool ended: false
            signal terminalRequested(var args, string cwd)
            signal restartRequested()
            function connectAgent(agent, theme, helper) { }
        }
    }
    TestCase {
        id: cases
        name: "VibebarAiPopup"
        when: windowShown
        function part(name) { const p=findChild(popup.mainItem,name); verify(p!==null,name); return p; }
        function fitsScreen() {
            verify(popup.y >= 0, "AI popup must stay below the top of the screen: " + popup.y);
            verify(popup.y + popup.height <= cases.Screen.height, "AI popup must fit the laptop screen");
            tryCompare(popup.mainItem.children[0], "opacity", 1);
        }
        function init() {
            ctl.openPopup="";
            part("ai-mode-tabs").current=1; // Never start an authenticated CLI in tests.
            part("ai-provider-selector").currentIndex=0;
            popup.nativeStarted=popup.providers.map(() => false);
            for(let i=0;i<popup.providers.length;i++) part("ai-chat-loader-"+i).sourceComponent=fakeTerminal;
            popup.ai=({});
            wait(500);
        }
        function cleanup() { ctl.openPopup=""; wait(50); }
        function test_entry_click_opens_and_closes_on_laptop() {
            mouseClick(pill,pill.width/2,pill.height/2);
            tryCompare(popup,"visible",true);wait(400);
            compare(popup.tab,-1);fitsScreen();
            mouseClick(pill,pill.width/2,pill.height/2);
            tryCompare(popup,"visible",false);
        }
        function test_provider_dropdown_and_chat_fit_screen() {
            ctl.openPopup="ai";tryCompare(popup,"visible",true);wait(400);
            const selector=part("ai-provider-selector");
            mouseClick(selector,selector.width/2,selector.height/2);
            tryCompare(selector.popup,"opened",true);wait(100);
            const choice=selector.popup.contentItem.itemAtIndex(1);verify(choice!==null);
            mouseClick(choice,choice.width/2,choice.height/2);
            tryCompare(selector,"currentIndex",1);tryCompare(selector.popup,"opened",false);
            compare(popup.providerKey,"codex");
            compare(popup.nativeStarted[0],false);
            part("ai-mode-tabs").current=0;
            tryCompare(part("ai-chat-loader-0"),"active",true);
            wait(400);fitsScreen();
            verify(part("ai-chat-loader-0").height > 100);
            verify(part("ai-chat-loader-0").height < 540);
        }
        function test_long_status_scrolls_inside_bounded_popup() {
            popup.ai={codex:{plan:"plus",limits:Array.from({length:20},(_,i)=>({name:"Limit "+i,used:50,resetAt:0}))}};
            ctl.openPopup="ai";
            part("ai-provider-selector").currentIndex=1;
            tryCompare(popup,"visible",true);wait(400);
            fitsScreen();
            const scroll=part("ai-popup-scroll");
            verify(scroll.contentItem.contentHeight > scroll.height);
            scroll.contentItem.contentY=scroll.contentItem.contentHeight-scroll.contentItem.height;
            verify(scroll.contentItem.contentY > 0);
        }
    }
}
