import QtQuick
import QtQuick.Window
import QtTest
import "../../package/contents/ui" as Bar
Item {
 width:800; height:900; visible:true
 QtObject {
  id: ctl
  property string openPopup:"settings"
  property bool preferencesBusy:false
  property string preferencesError:""
  signal preferencesSaved()
  property var saved:null
  property var preferences: {"version": 1, "appearance": {"font": "Iosevka Nerd Font", "scale": 1.0, "radius": 10, "background": "#1e1f25", "accent": "#aaaaac", "timeFormat": "HH:mm:ss"}, "modules": {"music": true, "ai": true, "timer": true, "weather": true, "tray": true, "workspaces": true}, "players": [{"id": "spotify", "label": "Spotify", "match": "spotify", "command": "spotify", "enabled": true}], "aiProviders": [{"key": "codex", "label": "Codex", "command": "codex", "desktopEntry": "chatgpt", "desktopCommand": "chatgpt", "enabled": true}, {"key": "opencode", "label": "OpenCode", "command": "opencode", "desktopEntry": "ai.opencode.desktop", "desktopCommand": "opencode-desktop", "enabled": true}]}
  property var aiProviders: preferences.aiProviders.filter(p=>p.enabled)
  function isPinned(n){return false;}
  function setPinned(n,on){}
  function popupClosed(n){openPopup="";}
  function savePreferences(value){saved=JSON.parse(JSON.stringify(value));preferences=saved;preferencesSaved();}
  function shq(s){return s;}
  function run(cmd,cb){if(cb)Qt.callLater(()=>cb('{"agents":[]}'));}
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

 Item { id:anchor; x:350;y:20;width:40;height:30 }
 Bar.SettingsWindow { id:popup;ctl:ctl;th:theme }
 Window { id:otherWindow; width:200; height:100; title:"Focus test" }
 Bar.AiPopup { id:aiPopup;ctl:ctl;th:theme;visualParent:anchor;ai:({}) }
 TestCase {
  name:"VibebarSettings";when:windowShown
  function field(n){const v=findChild(popup.mainItem,n);verify(v!==null,n);return v;}
  function test_z_native_terminal_compiles(){
   const c=Qt.createComponent(Qt.resolvedUrl("../../package/contents/ui/AttachedAgent.qml"));
   tryVerify(()=>c.status!==Component.Loading);compare(c.status,Component.Ready,c.errorString());
  }
  function test_z_main_compiles(){
   const c=Qt.createComponent(Qt.resolvedUrl("../../package/contents/ui/main.qml"));
   tryVerify(()=>c.status!==Component.Loading);compare(c.status,Component.Ready,c.errorString());
  }
  function test_customize_save_and_reopen(){
   popup.open();
   tryCompare(popup,"visible",true);wait(300);
   const fontSelector=field("settings-font");
   verify(!fontSelector.editable);verify(fontSelector.count>1);
   compare(fontSelector.model.length,Qt.fontFamilies().length);
   mouseClick(fontSelector,fontSelector.width/2,fontSelector.height/2);tryCompare(fontSelector.popup,"opened",true);
   const fontIndex=Math.max(0,fontSelector.find("Noto Sans"));
   fontSelector.popup.contentItem.positionViewAtIndex(fontIndex,ListView.Center);wait(100);
   const fontChoice=fontSelector.popup.contentItem.itemAtIndex(fontIndex);verify(fontChoice!==null);
   const selectedFont=fontChoice.text;
   compare(selectedFont,fontSelector.textAt(fontIndex));
   mouseClick(fontChoice,fontChoice.width/2,fontChoice.height/2);
   tryCompare(fontSelector.popup,"opened",false);
   compare(popup.draft.appearance.font,selectedFont);
   compare(field("settings-font-preview").font.family,selectedFont);
   const gap=field("settings-center-gap");
   gap.value=28;gap.valueModified();compare(popup.draft.appearance.centerGap,28);
   field("settings-accent").text="#812348";field("settings-accent").textEdited();
   compare(popup.draft.appearance.accent,"#812348");
   popup.page=1;wait(100);field("settings-player-name").text="VLC";field("settings-player-match").text="vlc";
   const add=field("settings-add-player");mouseClick(add,add.width/2,add.height/2);compare(popup.draft.players.length,2);wait(150);
   const toggle=field("settings-player-toggle-0");mouseClick(toggle.indicator,toggle.indicator.width/2,toggle.indicator.height/2);compare(popup.draft.players[0].enabled,false);
   popup.removeRow("players",0);compare(popup.draft.players[0].label,"VLC");
   popup.page=2;wait(100);
   const selector=field("settings-ai-preset");mouseClick(selector,selector.width/2,selector.height/2);tryCompare(selector.popup,"opened",true);
   const choice=selector.popup.contentItem.itemAtIndex(4);verify(choice!==null);mouseClick(choice,choice.width/2,choice.height/2);tryCompare(selector,"currentIndex",4);verify(popup.visible);
   field("settings-ai-name").text="My CLI";field("settings-ai-command").text="python3 -i";
   const addAI=field("settings-add-ai");mouseClick(addAI,addAI.width/2,addAI.height/2);compare(popup.draft.aiProviders.length,3);wait(150);
   compare(popup.draft.aiProviders[2].command,"python3 -i");
   const save=field("settings-save");mouseClick(save,save.width/2,save.height/2);compare(ctl.saved.players.length,1);compare(ctl.saved.aiProviders.length,3);compare(ctl.saved.appearance.accent,"#812348");
   compare(ctl.saved.appearance.font,selectedFont);
   compare(ctl.saved.appearance.centerGap,28);
   tryCompare(popup,"visible",false);
   popup.open();tryCompare(popup,"visible",true);compare(popup.draft.players[0].label,"VLC");
   compare(field("settings-font").currentText,selectedFont);
   ctl.preferences={appearance:ctl.preferences.appearance,modules:ctl.preferences.modules,players:[],aiProviders:[]};
   tryCompare(aiPopup,"providers",[]);
   verify(popup.mainItem.height<800);
   popup.close();
  }
  function test_independent_window_lifecycle(){
   const originalAccent=ctl.preferences.appearance.accent;
   popup.open();tryCompare(popup,"visible",true);
   compare(popup.transientParent,null);
   verify((popup.flags & Qt.Popup)!==Qt.Popup);
   verify((popup.flags & Qt.WindowStaysOnTopHint)===0);
   field("settings-accent").text="#471821";field("settings-accent").textEdited();
   otherWindow.show();otherWindow.requestActivate();wait(100);
   ctl.openPopup="system";wait(100);verify(popup.visible);
   popup.open();compare(popup.draft.appearance.accent,"#471821");
   popup.width=800;popup.height=600;wait(100);
   compare(popup.mainItem.width,760);compare(popup.mainItem.height,560);
   const cancel=field("settings-cancel");mouseClick(cancel,cancel.width/2,cancel.height/2);
   tryCompare(popup,"visible",false);compare(ctl.preferences.appearance.accent,originalAccent);
   popup.open();tryCompare(popup,"visible",true);compare(popup.draft.appearance.accent,originalAccent);
   popup.showMinimized();tryCompare(popup,"visibility",Window.Minimized);
   popup.open();tryCompare(popup,"visibility",Window.Windowed);
   popup.close();otherWindow.close();
  }
 }
}
