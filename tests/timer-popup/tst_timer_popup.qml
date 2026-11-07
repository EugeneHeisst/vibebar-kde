import QtQuick
import QtQuick.Window
import QtTest
import "../../package/contents/ui" as Bar
Item {
 width: 600; height: 650; visible: true
 QtObject {
  id: ctl
  property string openPopup: "timer"
  property bool timerBusy: false
  property string timerError: ""
  property var actions: []
  property bool failAlarm: false
  property var clockTimer: ({timers:[{id:"11111111111111111111111111111111",label:"Таймер",length:1200,remaining:541,text:"09:01",running:true,ringing:false,looping:true}]})
  function isPinned(name) { return false; }
  function setPinned(name, on) {}
  function popupClosed(name) { openPopup = ""; }
  function timerAction(action, target) {
   actions = actions.concat([{action:action,target:target}]);
   if (action === "create") clockTimer = {timers: clockTimer.timers.concat([{id:"22222222222222222222222222222222", label:"Таймер",length:300,remaining:300,text:"05:00",running:true,ringing:false,looping:false}])};
   if (action.indexOf("alarm-") === 0) {
    timerBusy = true;
    if (failAlarm) timerError = "Тестовая ошибка";
    else if (action === "alarm-create") {
     const data = JSON.parse(target);
     clockTimer = {timers: clockTimer.timers, alarms: clockTimer.alarms.concat([Object.assign({}, data, {id:"cccccccccccccccccccccccccccccccc",time:"09:15",repeat:"Пн, Вс",enabled:true,ringing:false,snoozed:false})])};
    }
    Qt.callLater(() => { timerBusy = false; });
   }
  }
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
 Item { id: anchor; x: 280; y: 20; width: 80; height: 30 }
 Bar.TimerPopup { id: popup; ctl: ctl; th: theme; visualParent: anchor }
 TestCase {
  name: "TimerPopup"
  when: windowShown
  function button(name) { const b = findChild(popup.mainItem,name); verify(b !== null, name); return b; }
  function press(name) { const b=button(name); mouseClick(b,b.width/2,b.height/2); }
  function init() {
   ctl.timerError = ""; ctl.timerBusy = false; ctl.actions = []; ctl.failAlarm = false;
   ctl.clockTimer = {timers:[{id:"11111111111111111111111111111111",label:"Таймер",length:1200,remaining:541,text:"09:01",running:true,ringing:false,looping:true}],
    alarms:[{id:"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",label:"На работу",hours:7,minutes:30,time:"07:30",days:31,repeat:"По будням",enabled:true,ringing:false,snoozed:false},
     {id:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",label:"Выходной",hours:9,minutes:0,time:"09:00",days:96,repeat:"По выходным",enabled:false,ringing:false,snoozed:false}]};
   popup.mode = 0; popup.creating = false;
   button("alarm-pane").editing = false;
   ctl.openPopup = "timer";
   tryCompare(popup,"visible",true); wait(300);
  }
  function test_alarm_selector_and_list() {
   const selector = button("clock-mode-selector");
   mouseClick(selector,selector.width/2,selector.height/2);
   tryCompare(selector.popup,"opened",true);
   wait(100);
   const alarmChoice = selector.popup.contentItem.itemAtIndex(1);
   verify(alarmChoice !== null);
   mouseClick(alarmChoice,alarmChoice.width/2,alarmChoice.height/2);
   tryCompare(popup,"mode",1); verify(popup.visible);
   verify(button("alarm-pane").visible); wait(350);
   verify(popup.mainItem.height < 700);
   grabImage(popup.mainItem).save("/tmp/serp-alarm-list.png");
   press("alarm-toggle-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa");
   compare(ctl.actions[0].action,"alarm-toggle"); tryCompare(ctl,"timerBusy",false);
   press("alarm-delete-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); compare(ctl.actions.length,1);
   press("alarm-delete-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); compare(ctl.actions[1].action,"alarm-delete");
  }
  function test_alarm_create_and_edit() {
   popup.mode = 1; wait(300); press("alarm-new"); wait(350);
   button("alarm-hours").value = "09"; button("alarm-minutes").value = "15";
   button("alarm-label").text = "Проверка";
   press("alarm-day-0"); press("alarm-day-6");
   grabImage(popup.mainItem).save("/tmp/serp-alarm-form.png");
   press("alarm-save");
   compare(ctl.actions[0].action,"alarm-create");
   const data = JSON.parse(ctl.actions[0].target);
   compare(data.hours,9); compare(data.minutes,15); compare(data.days,65); compare(data.label,"Проверка");
   tryCompare(button("alarm-pane"),"editing",false);
   press("alarm-edit-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
   compare(button("alarm-hours").value,"09"); compare(button("alarm-pane").repeatDays,96);
   button("alarm-hours").value = "08";
   press("alarm-save");
   compare(ctl.actions[1].action,"alarm-update");
   compare(JSON.parse(ctl.actions[1].target).id,"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
  }
  function test_alarm_invalid_and_error_keeps_form() {
   popup.mode = 1; wait(300); press("alarm-new");
   button("alarm-hours").value = "24"; compare(button("alarm-save").enabled,false);
   button("alarm-hours").value = "07"; compare(button("alarm-save").enabled,true);
   ctl.failAlarm = true; press("alarm-save"); tryCompare(ctl,"timerBusy",false);
   compare(button("alarm-pane").editing,true); compare(ctl.timerError,"Тестовая ошибка");
  }
  function test_alarm_ringing_controls() {
   ctl.clockTimer = {timers:[],alarms:[{id:"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",label:"Подъём",time:"07:30",hours:7,minutes:30,days:0,repeat:"Один раз",enabled:true,ringing:true,snoozed:false,snoozeMinutes:5}]};
   popup.mode = 1; wait(350);
   press("alarm-snooze-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"); compare(ctl.actions[0].action,"alarm-snooze");
   tryCompare(ctl,"timerBusy",false);
   press("alarm-dismiss-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"); compare(ctl.actions[1].action,"alarm-dismiss");
  }
  function test_popup() {
   tryCompare(popup,"visible",true); wait(700);
   verify(popup.mainItem.height > 300);
   press("timer-toggle"); compare(ctl.actions[0].action,"toggle");
   press("timer-reset"); compare(ctl.actions[1].action,"reset");
   press("timer-add-minute"); compare(ctl.actions[2].action,"add-minute");
   press("timer-loop"); compare(ctl.actions[3].action,"loop");
   press("timer-new"); compare(popup.newTimer,true); wait(400);
   press("timer-preset-5"); press("timer-create");
   compare(ctl.actions[4].action,"create"); compare(ctl.actions[4].target,"300");
   compare(popup.selectedId,"22222222222222222222222222222222");
   compare(popup.newTimer,false);
   ctl.clockTimer = {timers:[]}; compare(popup.newTimer,true);
  }
 }
}
