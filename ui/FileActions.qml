pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Native

Item {
    id: actions
    required property var catalog
    required property url location
    required property bool available
    readonly property bool blocking: menu.visible || prompt.visible || picker.visible
    property var names: []
    readonly property int count: names.length
    readonly property string fileName: names[0] || ""
    readonly property bool multiple: count > 1
    readonly property string description: multiple ?
        "Выбрано файлов — " + count + "\n" + names.slice(0, 3).join("\n") +
        (count > 3 ? "\n… и ещё " + (count - 3) : "") : fileName
    property string operation
    property string message
    property string status
    property bool busy: false
    property string pendingKind

    function start(kind) {
        if (!available || busy || blocking) return
        if (!catalog.selectionCount) return
        clearStatus.stop()
        status = ""
        busy = true
        pendingKind = kind
        catalog.captureFiles()
    }
    function choose(kind) {
        operation = kind
        if (kind === "copy" || kind === "move") {
            picker.currentFolder = location
            picker.open()
        } else {
            message = kind === "trash" ? description : ""
            if (kind === "rename") editor.text = multiple ? "Фото" : fileName
            prompt.open()
        }
    }
    function fail(error) {
        operation = "error"
        message = error
        prompt.open()
    }
    function submit(folder) {
        clearStatus.stop()
        status = "Выполняется операция…"
        busy = true
        catalog.applyFileAction(operation === "import" ? "copy" : operation, folder, editor.text)
    }
    Timer { id: clearStatus; interval: 2600; onTriggered: actions.status = "" }
    Connections {
        target: actions.catalog
        function onFilesPrepared(files) {
            actions.busy = false
            actions.names = files
            if (!files.length) {
                actions.fail("Выделение изменилось или файл недоступен. Выберите файлы заново.")
            } else if (actions.pendingKind === "menu") {
                menu.popup()
            } else actions.choose(actions.pendingKind)
        }
        function onImportReady(files) {
            actions.names = files
            actions.operation = "import"
            actions.message = actions.description + "\n" + decodeURIComponent(actions.location.toString())
            prompt.open()
        }
        function onFileProgress(done) {
            actions.status = "Выполнено " + done + " из " + actions.count
        }
        function onFileFinished(error) {
            actions.busy = false
            if (error) {
                actions.status = ""
                actions.fail(error)
                return
            }
            const result = { "import": "Скопировано", copy: "Скопировано", move: "Перемещено",
                             rename: "Переименовано", trash: "В корзине" }
            actions.status = result[actions.operation] + " · " +
                    (actions.multiple ? actions.count : actions.operation === "rename" ? editor.text : actions.fileName)
            clearStatus.restart()
        }
    }

    component Entry: MenuItem {
        id: entry
        required property string keyHint
        required property string kind
        implicitHeight: 34
        leftPadding: 12; rightPadding: 12
        onTriggered: actions.choose(kind)
        background: Rectangle {
            radius: 4
            color: entry.highlighted ? "#606060" : "transparent"
        }
        contentItem: Text {
            text: entry.text
            color: entry.highlighted ? "#ffffff" : "#282828"
            font.pixelSize: 14
            verticalAlignment: Text.AlignVCenter
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: entry.keyHint
                color: entry.highlighted ? "#eeeeee" : "#606060"
                font.pixelSize: 12
            }
        }
    }
    Menu {
        id: menu
        popupType: Popup.Item
        width: 306
        padding: 5
        modal: true
        dim: false
        background: Rectangle { radius: 6; color: "#eeeeee"; border.color: "#999999" }
        Entry { text: "Переименовать…"; kind: "rename"; keyHint: "F2" }
        Entry { text: "Копировать в папку…"; kind: "copy"; keyHint: "Ctrl+Shift+C" }
        Entry { text: "Переместить в папку…"; kind: "move"; keyHint: "Ctrl+Shift+M" }
        MenuSeparator { }
        Entry { text: "В корзину…"; kind: "trash"; keyHint: "Del" }
    }
    Native.FolderDialog {
        id: picker
        parentWindow: actions.Window.window
        title: actions.operation === "copy" ? "Копировать в папку" : "Переместить в папку"
        acceptLabel: actions.operation === "copy" ? "Копировать" : "Переместить"
        rejectLabel: "Отмена"
        onAccepted: actions.submit(selectedFolder)
    }
    Popup {
        id: prompt
        readonly property bool renaming: actions.operation === "rename"
        readonly property bool importing: actions.operation === "import"
        readonly property bool failed: actions.operation === "error"
        anchors.centerIn: parent
        width: Math.min(440, actions.width - 30)
        padding: 18
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        background: Rectangle { radius: 8; color: "#eeeeee"; border.color: "#aaaaaa" }
        onOpened: {
            if (renaming) {
                editor.forceActiveFocus()
                const dot = editor.text.lastIndexOf(".")
                editor.select(0, dot > 0 ? dot : editor.length)
            } else {
                cancel.forceActiveFocus()
            }
        }
        contentItem: Column {
            spacing: 14
            Text {
                text: prompt.renaming ? (actions.multiple ? "Общее имя для " + actions.count + " файлов" : "Переименовать файл") :
                      prompt.importing ? "Копировать в текущую папку?" :
                      prompt.failed ? "Операция не выполнена" : "Переместить в корзину?"
                color: "#333333"
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                visible: !prompt.renaming
                text: actions.message
                color: "#333333"
                textFormat: Text.PlainText
                font.pixelSize: 14
                wrapMode: Text.Wrap
                maximumLineCount: 6
                elide: Text.ElideMiddle
            }
            TextField {
                id: editor
                width: parent.width
                visible: prompt.renaming
                selectByMouse: true
                font.pixelSize: 15
                color: "#222222"
                background: Rectangle {
                    color: "white"; radius: 4
                    border.color: editor.activeFocus ? "#505050" : "#aaaaaa"
                }
                onAccepted: if (confirm.enabled) confirm.clicked()
            }
            Text {
                visible: prompt.renaming && actions.multiple
                width: parent.width
                text: visible ? actions.catalog.renameSample(editor.text) : ""
                elide: Text.ElideMiddle
                textFormat: Text.PlainText
                font.pixelSize: 13
                color: "#505050"
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Button {
                    id: cancel
                    text: prompt.failed ? "Закрыть" : "Отмена"
                    onClicked: prompt.close()
                    Keys.onReturnPressed: prompt.close()
                }
                Button {
                    id: confirm
                    visible: !prompt.failed
                    text: prompt.renaming ? "Переименовать" : prompt.importing ? "Копировать" : "В корзину"
                    enabled: !prompt.renaming || (editor.text.trim().length > 0 &&
                             editor.text !== actions.fileName && !editor.text.includes("/") &&
                             !editor.text.startsWith("."))
                    onClicked: {
                        prompt.close()
                        actions.submit(actions.location)
                    }
                }
            }
        }
    }
}
