import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Templates as Templates

Window {
    id: pop
    property var ctl
    property var th
    readonly property alias mainItem: layoutRoot
    title: "Настройки Vibebar KDE"
    width: 680
    height: 740
    minimumWidth: 600
    minimumHeight: 480
    color: th.barBg
    flags: Qt.Window
    modality: Qt.NonModal
    transientParent: null
    function open() {
        if (visibility === Window.Minimized) showNormal();
        else show();
        raise();
        requestActivate();
    }
    Connections {
        target: pop.ctl
        function onPreferencesSaved() { pop.close(); }
    }
    Shortcut { sequence: "Escape"; enabled: pop.visible; onActivated: pop.close() }
    property var draft: ({appearance:{}, modules:{}, players:[], aiProviders:[]})
    property int page: 0
    readonly property var fontFamilies: visible ? Qt.fontFamilies().slice().sort((a,b) => a.localeCompare(b)) : []
    property var playerPresets: [
        {label:"Spotify", match:"spotify", command:"spotify"},
        {label:"VLC", match:"vlc", command:"vlc"},
        {label:"Elisa", match:"org.kde.elisa", command:"elisa"},
        {label:"Волна", match:"volna", command:"volna"},
        {label:"Свой плеер", match:"", command:""}
    ]
    property var aiPresets: [
        {key:"codex",label:"Codex",command:"codex",desktopEntry:"chatgpt",desktopCommand:"chatgpt"},
        {key:"claude",label:"Claude",command:"claude",desktopEntry:"",desktopCommand:""},
        {key:"opencode",label:"OpenCode",command:"opencode",desktopEntry:"ai.opencode.desktop",desktopCommand:"opencode-desktop"},
        {key:"gemini",label:"Gemini CLI",command:"gemini",desktopEntry:"",desktopCommand:""},
        {key:"custom",label:"Свой CLI",command:"",desktopEntry:"",desktopCommand:""}
    ]
    onVisibleChanged: if (visible) { draft = JSON.parse(JSON.stringify(ctl.preferences)); ctl.preferencesError = ""; }
    function edit(group,key,value) { const d=JSON.parse(JSON.stringify(draft)); d[group][key]=value; draft=d; }
    function changeRow(group,index,enabled) { const d=JSON.parse(JSON.stringify(draft)); d[group][index].enabled=enabled; draft=d; }
    function removeRow(group,index) { const d=JSON.parse(JSON.stringify(draft)); d[group].splice(index,1); draft=d; }
    function addRow(group,value) { const d=JSON.parse(JSON.stringify(draft)); d[group].push(value); draft=d; }
    function unique(group,key) {
        const field=group==="players" ? "id" : "key"; let value=key, n=2;
        while(draft[group].some(p=>p[field]===value)) value=key+"_"+(n++);
        return value;
    }
    component Label: Text {
        color: pop.th.text; font.family: pop.th.font; font.pixelSize: pop.th.px(11)
        wrapMode: Text.Wrap
    }
    component Field: Controls.TextField {
        Layout.fillWidth: true
        color: pop.th.text; placeholderTextColor: pop.th.subtext1
        font.family: pop.th.font; font.pixelSize: pop.th.px(11)
        selectByMouse: true
        background: Rectangle { color: pop.th.surface1; radius: 6; border.color: parent.activeFocus ? pop.th.mauve : pop.th.surface2 }
    }
    component Button: Controls.Button {
        font.family: pop.th.font; font.pixelSize: pop.th.px(11)
        contentItem: Text { text: parent.text; font: parent.font; color: pop.th.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 6; color: parent.down ? pop.th.surface2 : parent.hovered ? Qt.lighter(pop.th.surface1,1.2) : pop.th.surface1 }
    }
    component Toggle: Controls.CheckBox {
        contentItem: Text { text: parent.text; leftPadding: parent.indicator.width+parent.spacing; color: pop.th.text; font.family: pop.th.font; font.pixelSize: pop.th.px(11); verticalAlignment: Text.AlignVCenter }
    }
    component Selector: Controls.ComboBox {
        Layout.fillWidth: true
        font.family: pop.th.font; font.pixelSize: pop.th.px(11)
        contentItem: TextInput { text: parent.displayText; readOnly: true; enabled: false; cursorVisible: false; color: pop.th.text; font: parent.font; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { color: pop.th.surface1; radius: 6; border.color: pop.th.surface2 }
        popup.parent: pop.mainItem
        popup.popupType: Controls.Popup.Item
    }
    ColumnLayout {
        id: layoutRoot
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12
        Label { text: "Настройки Vibebar KDE"; font.bold: true; font.pixelSize: pop.th.px(17) }
        STabs { th: pop.th; Layout.fillWidth: true; model:["Оформление", "Музыка", "AI CLI"]; current: pop.page; onCurrentChanged: pop.page=current }
        Controls.ScrollView {
            id: scroll
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ColumnLayout {
                width: scroll.availableWidth
                spacing: 12
                ColumnLayout {
                    visible: pop.page===0
                    Layout.fillWidth: true; spacing: 10
                    Label { text: "Оформление"; font.bold:true }
                    GridLayout {
                        columns: 2; Layout.fillWidth:true; columnSpacing:12; rowSpacing:8
                        Label { text:"Шрифт" }
                        Templates.ComboBox {
                            id: fontPicker
                            objectName: "settings-font"
                            Layout.fillWidth: true
                            implicitWidth: 240
                            implicitHeight: Math.max(34, contentItem.implicitHeight + topPadding + bottomPadding)
                            leftPadding: 10; rightPadding: 28; topPadding: 6; bottomPadding: 6
                            model: pop.visible ? pop.fontFamilies : []
                            currentIndex: model.indexOf(pop.draft.appearance.font || "")
                            displayText: currentIndex >= 0 ? currentText : (pop.draft.appearance.font || "Выберите шрифт")
                            onActivated: index => pop.edit("appearance", "font", pop.fontFamilies[index])
                            background: Rectangle { color: pop.th.surface1; radius: 6; border.color: pop.th.surface2 }
                            indicator: Text {
                                text: "▾"; color: pop.th.text; font.pixelSize: 14
                                x: fontPicker.width - width - 10
                                y: (fontPicker.height - height) / 2
                            }
                            contentItem: TextInput {
                                text: fontPicker.displayText
                                readOnly: true; enabled: false; cursorVisible: false; clip: true
                                color: pop.th.text
                                font.family: pop.draft.appearance.font || pop.th.font
                                font.pixelSize: pop.th.px(11)
                                verticalAlignment: Text.AlignVCenter
                            }
                            delegate: Controls.ItemDelegate {
                                required property string modelData
                                required property int index
                                width: fontPicker.width - 8
                                text: modelData
                                font.family: modelData
                                font.pixelSize: pop.th.px(11)
                                highlighted: fontPicker.highlightedIndex === index
                                contentItem: Text {
                                    text: parent.text; font: parent.font; color: pop.th.text
                                    elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    color: parent.highlighted ? pop.th.surface2 : pop.th.surface1
                                }
                            }
                            popup: Controls.Popup {
                                y: fontPicker.height
                                width: fontPicker.width
                                padding: 4
                                implicitHeight: Math.min(320, contentItem.implicitHeight + topPadding + bottomPadding)
                                popupType: Controls.Popup.Item
                                contentItem: ListView {
                                    clip: true
                                    implicitHeight: contentHeight
                                    model: fontPicker.popup.visible ? fontPicker.delegateModel : null
                                    currentIndex: fontPicker.highlightedIndex
                                    Controls.ScrollBar.vertical: Controls.ScrollBar { }
                                }
                                background: Rectangle { color: pop.th.surface1; radius: 6; border.color: pop.th.surface2 }
                            }
                        }
                        Label {
                            objectName: "settings-font-preview"
                            Layout.columnSpan: 2; Layout.fillWidth: true
                            text: "Пример: Музыка · Vibebar KDE · 12:34 · 0123456789"
                            font.family: pop.draft.appearance.font || pop.th.font
                            font.pixelSize: 20
                            wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                        Label { text:"Размер текста" }
                        Controls.SpinBox { objectName:"settings-scale"; from:75; to:150; stepSize:5; value:Math.round((pop.draft.appearance.scale||1)*100); onValueModified:pop.edit("appearance","scale",value/100) }
                        Label { text:"Отступ от часов · px" }
                        Controls.SpinBox { objectName:"settings-center-gap"; from:0; to:200; stepSize:2; value:pop.draft.appearance.centerGap ?? 12; onValueModified:pop.edit("appearance","centerGap",value) }
                        Label {
                            Layout.columnSpan: 2; Layout.fillWidth: true
                            text:"Расстояние между часами и боковыми модулями. Если места мало, боковые модули уменьшаются автоматически."
                            color:pop.th.subtext0
                        }
                        Label { text:"Скругление" }
                        Controls.SpinBox { objectName:"settings-radius"; from:0; to:24; value:pop.draft.appearance.radius||0; onValueModified:pop.edit("appearance","radius",value) }
                        Label { text:"Фон · #RRGGBB" }
                        Field { objectName:"settings-background"; text:pop.draft.appearance.background||""; onTextEdited:pop.edit("appearance","background",text) }
                        Label { text:"Акцент · #RRGGBB" }
                        Field { objectName:"settings-accent"; text:pop.draft.appearance.accent||""; onTextEdited:pop.edit("appearance","accent",text) }
                        Label { text:"Формат часов" }
                        Field { objectName:"settings-time"; text:pop.draft.appearance.timeFormat||""; onTextEdited:pop.edit("appearance","timeFormat",text) }
                    }
                    Label { text:"Модули"; font.bold:true }
                    Repeater {
                        model:[{key:"music",label:"Музыка"},{key:"ai",label:"AI CLI"},{key:"timer",label:"Таймер и будильник"},{key:"weather",label:"Погода"},{key:"tray",label:"Системный трей"},{key:"workspaces",label:"Рабочие столы"}]
                        delegate: Toggle { required property var modelData; text:modelData.label; checked:pop.draft.modules[modelData.key]!==false; onClicked:pop.edit("modules",modelData.key,checked) }
                    }
                }
                ColumnLayout {
                    visible:pop.page===1; Layout.fillWidth:true; spacing:10
                    Label { text:"Плееры в музыкальном модуле"; font.bold:true }
                    Label { text:"Отмеченные плееры доступны в модуле. MPRIS — идентификатор приложения, например spotify или vlc."; Layout.fillWidth:true; color:pop.th.subtext0 }
                    Repeater {
                        model:pop.draft.players
                        delegate: RowLayout {
                            required property var modelData; required property int index
                            Layout.fillWidth:true
                            Toggle { objectName:"settings-player-toggle-"+index; text:modelData.label; checked:modelData.enabled; onClicked:pop.changeRow("players",index,!modelData.enabled) }
                            Label { text:modelData.match; color:pop.th.subtext0; Layout.fillWidth:true; elide:Text.ElideRight; maximumLineCount:1 }
                            Button { text:"Убрать"; onClicked:pop.removeRow("players",index) }
                        }
                    }
                    Label { visible:pop.draft.players.length===0; text:"Плееров нет. Добавьте приложение ниже." }
                    Label { text:"Добавить плеер"; font.bold:true }
                    Selector { id:musicPreset; objectName:"settings-player-preset"; model:pop.playerPresets.map(p=>p.label); onActivated:{ const p=pop.playerPresets[currentIndex]; musicName.text=p.label; musicMatch.text=p.match; musicCommand.text=p.command; } }
                    Label { text:"Название"; color:pop.th.subtext0 }
                    Field { id:musicName; objectName:"settings-player-name"; text:"Spotify"; placeholderText:"Название" }
                    Label { text:"Идентификатор MPRIS"; color:pop.th.subtext0 }
                    Field { id:musicMatch; objectName:"settings-player-match"; text:"spotify"; placeholderText:"Идентификатор MPRIS" }
                    Label { text:"Команда запуска · необязательно"; color:pop.th.subtext0 }
                    Field { id:musicCommand; text:"spotify"; placeholderText:"Команда запуска · необязательно" }
                    Button { objectName:"settings-add-player"; text:"Добавить плеер"; enabled:musicName.text.trim()!=="" && musicMatch.text.trim()!==""; onClicked:pop.addRow("players",{id:pop.unique("players","player"),label:musicName.text.trim(),match:musicMatch.text.trim().toLowerCase(),command:musicCommand.text.trim(),enabled:true}) }
                }
                ColumnLayout {
                    visible:pop.page===2; Layout.fillWidth:true; spacing:10
                    Label { text:"CLI в модуле AI"; font.bold:true }
                    Label { text:"Команда запускается в терминале модуля. CLI должен быть установлен и авторизован на этом компьютере. Лимиты доступны для Codex и Claude; остальные CLI работают без счётчика квоты."; Layout.fillWidth:true; color:pop.th.subtext0 }
                    Repeater {
                        model:pop.draft.aiProviders
                        delegate: RowLayout {
                            required property var modelData; required property int index
                            Layout.fillWidth:true
                            Toggle { text:modelData.label; checked:modelData.enabled; onClicked:pop.changeRow("aiProviders",index,!modelData.enabled) }
                            Label { text:modelData.command; Layout.fillWidth:true; color:pop.th.subtext0; elide:Text.ElideRight; maximumLineCount:1 }
                            Button { text:"Убрать"; onClicked:pop.removeRow("aiProviders",index) }
                        }
                    }
                    Label { visible:pop.draft.aiProviders.length===0; text:"CLI не выбраны. Добавьте CLI ниже." }
                    Label { text:"Добавить CLI"; font.bold:true }
                    Selector { id:aiPreset; objectName:"settings-ai-preset"; model:pop.aiPresets.map(p=>p.label); onActivated:{ const p=pop.aiPresets[currentIndex]; aiName.text=p.label; aiCommand.text=p.command; } }
                    Label { text:"Название"; color:pop.th.subtext0 }
                    Field { id:aiName; objectName:"settings-ai-name"; text:"Codex"; placeholderText:"Название" }
                    Label { text:"Команда CLI и аргументы"; color:pop.th.subtext0 }
                    Field { id:aiCommand; objectName:"settings-ai-command"; text:"codex"; placeholderText:"Команда CLI и аргументы" }
                    Button {
                        objectName:"settings-add-ai"; text:"Добавить CLI"; enabled:aiName.text.trim()!=="" && aiCommand.text.trim()!==""
                        onClicked:{ const preset=pop.aiPresets[aiPreset.currentIndex]; const key=pop.unique("aiProviders",preset.key==="custom" ? "custom" : preset.key); pop.addRow("aiProviders",{key:key,label:aiName.text.trim(),command:aiCommand.text.trim(),desktopEntry:preset.desktopEntry,desktopCommand:preset.desktopCommand,enabled:true}); }
                    }
                }
            }
        }
        Label { visible:pop.ctl.preferencesError!==""; text:pop.ctl.preferencesError; color:pop.th.red; Layout.fillWidth:true }
        RowLayout {
            Layout.fillWidth:true
            Label { text:"Изменения сохраняются для всех панелей."; color:pop.th.subtext0; Layout.fillWidth:true }
            Button { objectName:"settings-cancel"; text:"Отмена"; onClicked:pop.close() }
            Button { objectName:"settings-save"; text:pop.ctl.preferencesBusy ? "Сохранение…" : "Применить"; enabled:!pop.ctl.preferencesBusy; onClicked:pop.ctl.savePreferences(pop.draft) }
        }
    }
}
