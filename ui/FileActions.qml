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
        qsTr("Files selected — %1").arg(count) + "\n" + names.slice(0, 3).join("\n") +
        (count > 3 ? "\n" + qsTr("… and %1 more").arg(count - 3) : "") : fileName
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
            if (kind === "rename") editor.text = multiple ? qsTr("Photo") : fileName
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
        status = qsTr("Working…")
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
                actions.fail(qsTr("The selection changed or a file is unavailable. Select the files again."))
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
            actions.status = qsTr("Completed %1 of %2").arg(done).arg(actions.count)
        }
        function onFileFinished(error) {
            actions.busy = false
            if (error) {
                actions.status = ""
                actions.fail(error)
                return
            }
            const result = { "import": qsTr("Copied"), copy: qsTr("Copied"), move: qsTr("Moved"),
                             rename: qsTr("Renamed"), trash: qsTr("Moved to trash") }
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
        Entry { text: qsTr("Rename…"); kind: "rename"; keyHint: "F2" }
        Entry { text: qsTr("Copy to folder…"); kind: "copy"; keyHint: "Ctrl+Shift+C" }
        Entry { text: qsTr("Move to folder…"); kind: "move"; keyHint: "Ctrl+Shift+M" }
        MenuSeparator { }
        Entry { text: qsTr("Move to trash…"); kind: "trash"; keyHint: "Del" }
    }
    Native.FolderDialog {
        id: picker
        parentWindow: actions.Window.window
        title: actions.operation === "copy" ? qsTr("Copy to folder") : qsTr("Move to folder")
        acceptLabel: actions.operation === "copy" ? qsTr("Copy") : qsTr("Move")
        rejectLabel: qsTr("Cancel")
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
                text: prompt.renaming ? (actions.multiple ? qsTr("Base name for %1 files").arg(actions.count) : qsTr("Rename file")) :
                      prompt.importing ? qsTr("Copy to the current folder?") :
                      prompt.failed ? qsTr("Operation failed") : qsTr("Move to trash?")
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
                    text: prompt.failed ? qsTr("Close") : qsTr("Cancel")
                    onClicked: prompt.close()
                    Keys.onReturnPressed: prompt.close()
                }
                Button {
                    id: confirm
                    visible: !prompt.failed
                    text: prompt.renaming ? qsTr("Rename") : prompt.importing ? qsTr("Copy") : qsTr("Move to trash")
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
