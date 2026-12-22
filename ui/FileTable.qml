pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: table
    required property var viewer
    required property var catalog
    required property var settings
    required property var actions
    color: "#eeeeee"
    clip: true

    readonly property int rowHeight: 30
    readonly property int pageStep: Math.max(1, Math.floor(list.height / rowHeight) - 1)
    readonly property bool compact: width < 960
    readonly property int barSize: 14
    readonly property int minimumColumnsWidth: 546
    readonly property int minimumTableWidth: minimumColumnsWidth + barSize
    // Compute overflow from the unreserved area first so the two bars cannot
    // keep each other visible after resizing or filtering the list.
    readonly property bool needsVertical: list.count * rowHeight >
        height - columnHeaders.height - (width < minimumColumnsWidth ? barSize : 0)
    readonly property bool needsHorizontal: list.width < minimumColumnsWidth
    readonly property int fullWidth: Math.max(list.width, minimumColumnsWidth)
    readonly property int formatWidth: compact ? 74 : 110
    readonly property int pixelWidth: compact ? 116 : 172
    readonly property int sizeWidth: compact ? 90 : 162
    readonly property int dateWidth: compact ? 160 : 198
    readonly property int nameWidth: fullWidth - formatWidth - pixelWidth - sizeWidth - dateWidth

    function reveal(index) { list.positionViewAtIndex(index, ListView.Contain) }
    function cancelFlick() { list.cancelFlick() }
    function sort(key) {
        settings.descending = settings.orderKey === key && !settings.descending
        settings.orderKey = key
        catalog.setView(key, settings.descending, catalog.filter)
    }

    component Cell: Text {
        height: table.rowHeight
        verticalAlignment: Text.AlignVCenter
        font.family: "Noto Sans"
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideMiddle
        leftPadding: table.compact ? 7 : 12
        rightPadding: leftPadding
    }

    component Heading: Rectangle {
        id: heading
        required property int sortKey
        required property string title
        readonly property bool active: table.settings.orderKey === sortKey
        height: 34
        color: hit.containsMouse ? "#e5e5e5" : active ? "#c9c9c9" : "#d7d7d7"
        Cell {
            text: heading.title + (heading.active ? (table.settings.descending ? "  ↓" : "  ↑") : "")
            anchors.fill: parent
            font.weight: Font.DemiBold
            color: "#292929"
        }
        Rectangle { width: 1; height: parent.height; anchors.right: parent.right; color: "#b3b3b3" }
        MouseArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            enabled: table.viewer.ready
            onClicked: table.sort(heading.sortKey)
        }
    }

    Row {
        id: columnHeaders
        x: -list.contentX
        Heading { title: qsTr("File name"); sortKey: 0; width: table.nameWidth }
        Heading { title: qsTr("Format"); sortKey: 4; width: table.formatWidth }
        Heading { title: qsTr("Resolution"); sortKey: 3; width: table.pixelWidth }
        Heading { title: table.compact ? qsTr("Size") : qsTr("File size"); sortKey: 2; width: table.sizeWidth }
        Heading { title: qsTr("Date modified"); sortKey: 1; width: table.dateWidth }
    }
    Rectangle {
        visible: table.needsVertical
        anchors.right: parent.right
        width: table.barSize; height: columnHeaders.height
        color: "#d7d7d7"
    }
    ListView {
        id: list
        anchors {
            top: columnHeaders.bottom; bottom: parent.bottom
            left: parent.left; right: parent.right
            rightMargin: table.needsVertical ? table.barSize : 0
            bottomMargin: table.needsHorizontal ? table.barSize : 0
        }
        clip: true
        contentWidth: table.fullWidth
        flickableDirection: Flickable.HorizontalAndVerticalFlick
        model: table.visible ? table.catalog : null
        keyNavigationEnabled: false
        currentIndex: -1
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: FileScrollBar {
            parent: table
            visible: table.needsVertical
            x: list.width; y: list.y
            width: table.barSize; height: list.height
        }
        ScrollBar.horizontal: FileScrollBar {
            parent: table
            visible: table.needsHorizontal
            y: list.y + list.height
            width: list.width; height: table.barSize
        }
        delegate: Rectangle {
            id: entry
            required property int index
            required property string fileName
            required property url fileUrl
            readonly property bool selected: table.catalog.selectionCount > 0 && table.catalog.isMarked(index)
            readonly property color ink: selected ? "#ffffff" : "#272727"
            property var details: ({})
            property int token: 0
            width: table.fullWidth
            height: table.rowHeight
            color: selected ? "#565656" : pointer.containsMouse ? "#dddddd" : index % 2 ? "#ededed" : "#f7f7f7"

            function load() {
                if (token) table.catalog.cancelRow(token)
                token = table.catalog.requestRow(fileUrl)
            }
            Component.onCompleted: load()
            Connections {
                target: table.viewer.languages
                function onChoiceChanged() { entry.load() }
            }
            Component.onDestruction: if (token && table.catalog) table.catalog.cancelRow(token)
            Connections {
                target: table.catalog
                function onRowDetails(id, values) {
                    if (entry.token !== id) return
                    entry.details = values
                    entry.token = 0
                }
                function onModified(row) { if (entry.index === row) entry.load() }
            }
            Row {
                Cell { width: table.nameWidth; text: entry.fileName; color: entry.ink }
                Cell { width: table.formatWidth; text: entry.details.format || "—"; color: entry.ink }
                Cell { width: table.pixelWidth; text: entry.details.pixels || (entry.token ? "…" : "—"); color: entry.ink }
                Cell { width: table.sizeWidth; text: entry.details.bytes || "—"; color: entry.ink }
                Cell { width: table.dateWidth; text: entry.details.modified || "—"; color: entry.ink }
            }
            Rectangle {
                visible: table.viewer.idx === entry.index && table.catalog.selectionCount > 1
                width: 4; height: parent.height
                color: "#aaaaaa"
            }
            FilePointer {
                id: pointer
                viewer: table.viewer
                actions: table.actions
                rowIndex: entry.index
                selected: entry.selected
                ToolTip.visible: containsMouse && !pressed && !table.viewer.viewerBlocked && !list.moving
                ToolTip.delay: 750
                ToolTip.text: entry.fileName + (entry.details.exact ? "  ·  " + entry.details.exact : "")
            }
        }
    }
}
