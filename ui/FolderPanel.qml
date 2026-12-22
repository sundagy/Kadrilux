pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: panel
    required property var catalog
    required property bool ready
    signal closeRequested()
    property bool historyOpen: false
    onHistoryOpenChanged: if (!historyOpen) reveal.restart()
    readonly property var nav: catalog.navigation
    readonly property string currentPath: nav.path
    readonly property bool pinned: nav.favorites.indexOf(currentPath) >= 0
    readonly property var folders: catalog.createFolderTree(panel)
    color: "#dedede"
    clip: true

    function leaf(path) {
        return path.substring(path.lastIndexOf("/") + 1) || "/"
    }
    function open(path) {
        if (ready && path !== currentPath) catalog.openFolder(path)
        else reveal.restart()
    }
    function showCurrent() {
        if (!currentPath || historyOpen) return
        const idx = catalog.folderIndex(currentPath)
        if (!idx.valid) return
        tree.expandToIndex(idx)
        tree.forceLayout()
        const row = tree.rowAtIndex(idx)
        if (row < 0) return
        if (!tree.isExpanded(row)) tree.expand(row)
        tree.forceLayout()
        tree.positionViewAtRow(row, TableView.AlignVCenter)
    }
    onCurrentPathChanged: {
        historyOpen = false
        reveal.restart()
    }
    Component.onCompleted: reveal.restart()
    Timer { id: reveal; interval: 35; onTriggered: panel.showCurrent() }
    Connections {
        target: panel.folders
        function onDirectoryLoaded(path) {
            if (path === panel.currentPath || panel.currentPath.startsWith(path === "/" ? "/" : path + "/"))
                reveal.restart()
        }
    }
    component Caption: Text {
        color: "#303030"
        font.family: "Noto Sans"
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Tool: Rectangle {
        id: button
        required property string glyph
        required property string hint
        signal clicked()
        width: 30; height: 28; radius: 5
        opacity: enabled ? 1 : .35
        color: mouse.containsMouse ? "#f5f5f5" : "transparent"
        ToolTip.text: hint
        ToolTip.delay: 450
        ToolTip.visible: mouse.containsMouse
        Accessible.name: hint
        Accessible.role: Accessible.Button
        Caption { anchors.centerIn: parent; text: button.glyph; font.pixelSize: 18 }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }
    Row {
        x: 7; y: 6; spacing: 3
        Tool {
            glyph: "←"; hint: qsTr("Back · Alt+←")
            enabled: panel.ready && panel.nav.back
            onClicked: panel.catalog.travel(-1)
        }
        Tool {
            glyph: "→"; hint: qsTr("Forward · Alt+→")
            enabled: panel.ready && panel.nav.forward
            onClicked: panel.catalog.travel(1)
        }
        Tool {
            glyph: "↑"; hint: qsTr("Up one level · Alt+↑")
            enabled: panel.ready && panel.currentPath !== "/"
            onClicked: panel.open(panel.nav.parentPath)
        }
        Tool {
            glyph: "⌂"; hint: qsTr("Home folder · Alt+Home")
            enabled: panel.ready
            onClicked: panel.open(panel.nav.home)
        }
    }
    Tool {
        anchors.right: parent.right; anchors.rightMargin: 7; y: 6
        glyph: "×"; hint: qsTr("Hide panel · F9")
        onClicked: panel.closeRequested()
    }
    Rectangle {
        id: location
        x: 8; y: 40; width: panel.width - 16; height: 34; radius: 5
        color: "#ededed"; border.color: "#bdbdbd"
        Caption {
            x: 9; width: parent.width - 46; height: parent.height
            text: panel.currentPath
            elide: Text.ElideLeft
        }
        MouseArea {
            id: pathHover
            anchors.fill: parent; anchors.rightMargin: 33
            hoverEnabled: true
            ToolTip.text: panel.currentPath
            ToolTip.visible: containsMouse
            ToolTip.delay: 550
            onClicked: reveal.restart()
        }
        Tool {
            anchors.right: parent.right; anchors.rightMargin: 2; y: 3
            glyph: panel.pinned ? "★" : "☆"
            hint: (panel.pinned ? qsTr("Remove from favorites") : qsTr("Add to favorites")) + " · Ctrl+D"
            enabled: panel.ready && !!panel.currentPath
            onClicked: panel.catalog.setFavorite(panel.currentPath, !panel.pinned)
        }
    }
    Caption {
        x: 13; y: 80; height: 28; text: qsTr("Favorites")
        font.weight: Font.DemiBold
    }
    ListView {
        id: bookmarks
        x: 7; y: 108; width: panel.width-14
        height: Math.min(Math.max(1,count)*30,Math.floor(panel.height/100)*30)
        clip: true
        model: panel.nav.favorites
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { width: 5 }
        Caption {
            x: 6; height: 30; width: parent.width-10
            visible: !bookmarks.count
            font.pixelSize: 12; color: "#555555"
            text: qsTr("☆  Add the folder above")
        }
        delegate: Rectangle {
            id: mark
            required property string modelData
            width: bookmarks.width-4; height: 30; radius: 4
            color: bookmarkHover.containsMouse ? "#f4f4f4" :
                    modelData === panel.currentPath ? "#c8c8c8" : "transparent"
            Caption { x: 6; height: 30; text: "★"; color: "#606060" }
            Caption { x: 27; height: 30; width: parent.width - 58; text: panel.leaf(mark.modelData) }
            MouseArea {
                id: bookmarkHover
                anchors.fill: parent; anchors.rightMargin: 30
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                ToolTip.visible: containsMouse; ToolTip.delay: 450
                ToolTip.text: mark.modelData
                onClicked: panel.open(mark.modelData)
            }
            Tool {
                anchors.right: parent.right; y: 1
                glyph: "×"; hint: qsTr("Remove from favorites")
                onClicked: panel.catalog.setFavorite(mark.modelData, false)
            }
        }
    }
    Rectangle { y: bookmarks.y+bookmarks.height+6; width: parent.width; height: 1; color: "#bcbcbc" }
    Caption {
        id: heading
        x: 13; y: bookmarks.y+bookmarks.height+10; height: 30
        text: panel.historyOpen ? qsTr("History") : qsTr("Folders"); font.weight: Font.DemiBold
    }
    Rectangle {
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: heading.verticalCenter
        width: 82; height: 24; radius: 4
        color: switcher.containsMouse ? "#f5f5f5" : "#cfcfcf"
        Caption {
            anchors.centerIn: parent
            text: panel.historyOpen ? qsTr("Show folders") : qsTr("History")
            font.pixelSize: 12
        }
        MouseArea {
            id: switcher
            hoverEnabled: true
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.historyOpen = !panel.historyOpen
        }
    }
    ListView {
        id: history
        anchors.fill: tree
        visible: panel.historyOpen
        clip: true
        model: visible ? panel.nav.visits.slice().reverse() : []
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { width: 6 }
        onVisibleChanged: if (visible) Qt.callLater(function() {
            history.positionViewAtIndex(history.count - 1 - panel.nav.position, ListView.Contain)
        })
        delegate: Rectangle {
            id: visit
            required property string modelData
            required property int index
            readonly property int entry: history.count - index - 1
            readonly property bool active: entry === panel.nav.position
            width: history.width - 6; height: 46; radius: 4
            color: active ? "#606060" : visitHover.containsMouse ? "#f4f4f4" : "transparent"
            Caption {
                x: 9; y: 3; width: parent.width - 18; height: 21
                text: panel.leaf(visit.modelData)
                font.weight: Font.DemiBold
                color: visit.active ? "white" : "#303030"
            }
            Caption {
                x: 9; y: 23; width: parent.width - 18; height: 19
                text: visit.modelData; elide: Text.ElideLeft
                font.pixelSize: 12
                color: visit.active ? "#eeeeee" : "#555555"
            }
            MouseArea {
                id: visitHover
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                ToolTip.visible: containsMouse; ToolTip.delay: 450
                ToolTip.text: visit.modelData
                onClicked: {
                    if (!panel.ready) return
                    panel.catalog.visit(visit.entry)
                    panel.historyOpen = false
                }
            }
        }
    }
    TreeView {
        id: tree
        visible: !panel.historyOpen
        anchors { left: parent.left; right: parent.right; top: heading.bottom; bottom: parent.bottom }
        anchors.margins: 5
        clip: true
        model: panel.folders
        pointerNavigationEnabled: false
        keyNavigationEnabled: false
        boundsBehavior: Flickable.StopAtBounds
        columnWidthProvider: column => tree.width - 6
        onWidthChanged: forceLayout()
        ScrollBar.vertical: ScrollBar { width: 6 }
        delegate: Rectangle {
            id: branch
            required property int row
            required property int depth
            required property bool expanded
            required property bool hasChildren
            required property string filePath
            required property string fileName
            readonly property bool active: filePath === panel.currentPath
            readonly property int indent: Math.min(depth*13, width-100)
            implicitWidth: 180; implicitHeight: 28; radius: 4
            color: active ? "#606060" : hover.containsMouse ? "#f1f1f1" : "transparent"
            Caption {
                x: branch.indent; width: 20; height: parent.height
                horizontalAlignment: Text.AlignHCenter
                text: !branch.hasChildren ? "" : branch.expanded ? "▾" : "▸"
                color: branch.active ? "#ffffff" : "#505050"
            }
            Rectangle {
                x: branch.indent+22; y: 10; width: 15; height: 10; radius: 2
                color: branch.active ? "#f4f4f4" : "#898989"
                Rectangle { y: -2; width: 7; height: 4; radius: 1; color: parent.color }
            }
            Caption {
                x: branch.indent+44; width: parent.width-x-5; height: parent.height
                text: branch.fileName || "/"
                color: branch.active ? "#ffffff" : "#303030"
            }
            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                ToolTip.text: branch.filePath
                ToolTip.visible: containsMouse; ToolTip.delay: 600
                onClicked: mouse => {
                    if (mouse.x < branch.indent+21 && branch.hasChildren) tree.toggleExpanded(branch.row)
                    else panel.open(branch.filePath)
                }
            }
        }
    }
    Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: "#b0b0b0" }
}
