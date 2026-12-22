pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtCore
import QtQuick.Dialogs
import QtQuick.Controls

Window {
    id: win
    visible: false
    width: 1200; height: 800
    minimumWidth: 860; minimumHeight: 540
    x: 40; y: 40
    Settings {
        id: preferences
        location: StandardPaths.writableLocation(StandardPaths.GenericStateLocation) + "/Kadrilux/window.ini"
        category: "MainWindow"
        property rect normal: Qt.rect(40,40,1200,800)
        property bool maximized: false
        property int thumbStep: 2
        property bool tableMode: false
        property int orderKey: 0
        property bool descending: false
        property bool foldersOpen: false
        property int slideSeconds: 3
        property bool slideRandom: false
        property bool slideFade: true
        property bool slideLoop: true
    }
    readonly property bool compositorPlaces: Qt.platform.pluginName.startsWith("wayland")
    property bool restoreMax: false
    property bool infoOpen: false
    property bool fullscreen: false
    property bool wasViewing: false
    property bool hadInfo: false
    // A transient tool window leaves KWin's saved geometry for the main window intact.
    Window {
        id: presentation
        title: qsTr("Kadrilux · Full screen")
        flags: Qt.Tool | Qt.FramelessWindowHint
        transientParent: win
        screen: win.screen
        width: screen.width; height: screen.height
        color: win.imageBackground
        onClosing: event => {
            if (player.active) {
                event.accepted = false
                Qt.callLater(win.stopSlides)
            } else if (win.fullscreen) Qt.callLater(win.close)
        }
        Loader {
            id: player
            anchors.fill: parent
            z: 200
            active: false
            sourceComponent: SlideShow {
                settings: preferences
                catalog: win.catalog
                backdrop: win.imageBackground
                onFinished: win.stopSlides()
                onQuitRequested: win.close()
                Component.onCompleted: begin()
            }
        }
    }
    readonly property bool viewerBlocked: fileActions.blocking || gridOptions.visible ||
                                          chooser.visible || slideOptions.visible || player.active
    readonly property bool canPlay: ready && !catalog.sorting && fileCount > 1 && !fileActions.busy
    function startSlides() {
        if (!canPlay || player.active) return
        slideOptions.close()
        wheelMotion.stop()
        if (!fullscreen) {
            rememberWindow()
            presentation.showFullScreen()
            presentation.requestActivate()
        }
        player.active = true
    }
    function stopSlides() {
        if (!player.active) return
        player.active = false
        if (!fullscreen) {
            presentation.hide()
            requestActivate()
        }
    }
    function toggleFullscreen() {
        if (!fullscreen) {
            if (!current) return
            rememberWindow()
            wasViewing = viewing
            hadInfo = infoOpen
            infoOpen = false
            if (!viewing) view(true)
            fullscreen = true
            presentation.showFullScreen()
            presentation.requestActivate()
        } else {
            fullscreen = false
            presentation.hide()
            infoOpen = hadInfo
            if (!wasViewing && current) view(false)
            requestActivate()
        }
    }
    function handleEscape() {
        if (fullscreen) toggleFullscreen()
        else if (infoOpen) infoOpen = false
        else if (!viewing && catalog.selectionCount !== 1) select(idx)
        else view(false)
    }
    Component.onCompleted: {
        catalog.setView(preferences.orderKey, preferences.descending, [])
        const r = preferences.normal
        const screens = Application.screens
        const screen = screens.find(s => r.x >= s.virtualX && r.y >= s.virtualY &&
                                    r.x < s.virtualX + s.width && r.y < s.virtualY + s.height) || screens[0]
        width = Math.min(screen.width, Math.max(minimumWidth, r.width))
        height = Math.min(screen.height, Math.max(minimumHeight, r.height))
        if (!compositorPlaces) {
            x = Math.max(screen.virtualX, Math.min(r.x, screen.virtualX + screen.width - width))
            y = Math.max(screen.virtualY, Math.min(r.y, screen.virtualY + screen.height - height))
        }
        restoreMax = preferences.maximized
        show()
    }
    // Let the compositor record the normal geometry before maximizing.
    onFrameSwapped: {
        if (restoreMax) {
            restoreMax = false
            showMaximized()
        }
    }
    function rememberWindow() {
        if (fullscreen) return
        if (visibility === Window.Windowed && !restoreMax) {
            preferences.normal = Qt.rect(x,y,width,height)
            preferences.maximized = false
        } else if (visibility === Window.Maximized) {
            preferences.maximized = true
        }
    }
    Timer { id: saveDelay; interval: 200; onTriggered: win.rememberWindow() }
    onXChanged: saveDelay.restart()
    onYChanged: saveDelay.restart()
    onWidthChanged: saveDelay.restart()
    onHeightChanged: saveDelay.restart()
    onVisibilityChanged: saveDelay.restart()
    onClosing: {
        if (fullscreen || player.active) presentation.hide()
        rememberWindow()
        preferences.sync()
    }
    readonly property color toolbarGray: "#d6d6d6"
    readonly property color imageBackground: "#505050"
    readonly property color textColor: "#333333"
    readonly property color lightText: "#f4f4f4"
    readonly property color selection: "#606060"
    readonly property color outline: "#ababab"
    color: "#c4c4c4"
    palette.window: toolbarGray
    palette.windowText: textColor
    palette.text: textColor
    palette.highlight: selection
    palette.highlightedText: lightText
    palette.toolTipBase: "#eeeeee"
    palette.toolTipText: textColor
    title: "Kadrilux"
    required property var catalog
    required property var languages
    Connections {
        target: win.languages
        function onChoiceChanged() {
            if (win.infoOpen) pane.inspect()
            win.folderNotice = ""
            if (!fileActions.busy) fileActions.status = ""
        }
    }
    required property string initialFile
    property url location
    property string errorMessage: ""
    onActiveChanged: if (active && catalog) catalog.refreshFavorites()
    property string folderNotice: ""
    Timer { id: hideNotice; interval: 2600; onTriggered: win.folderNotice = "" }
    property string directory: ""
    property bool ready: false
    property bool viewing: initialFile.length > 0
    readonly property bool inTable: !viewing && preferences.tableMode
    readonly property int rowStep: inTable ? 1 : grid.columns
    onInTableChanged: Qt.callLater(win.reveal)
    readonly property int idx: catalog.selected
    readonly property int fileCount: catalog.count
    readonly property var current: fileCount ? catalog.current : null
    onFileCountChanged: if (!fileCount) {
        if (player.active) stopSlides()
        if (fullscreen) toggleFullscreen()
        viewing = false
        infoOpen = false
    }
    function toggleFolders() {
        if (viewing) {
            view(false)
            preferences.foldersOpen = true
        } else preferences.foldersOpen = !preferences.foldersOpen
        Qt.callLater(reveal)
    }
    function rescan(force) {
        if (ready) catalog.scan(location, force)
    }
    function reveal() {
        if (!fileCount || viewing) return
        if (inTable) table.reveal(idx)
        else grid.positionViewAtIndex(idx, GridView.Contain)
    }
    function stopScroll() {
        wheelMotion.stop()
        if (inTable) table.cancelFlick()
        else grid.cancelFlick()
    }
    FolderDialog {
        id: chooser
        title: qsTr("Open folder")
        acceptLabel: qsTr("Open")
        rejectLabel: qsTr("Cancel")
        onAccepted: win.catalog.scan(selectedFolder)
    }
    Connections {
        target: win.catalog
        function onFolderNotice(message) {
            win.folderNotice = message
            hideNotice.restart()
        }
        function onScanStarted() {
            win.folderNotice = ""
            win.ready = false
        }
        function onProblem(message) {
            win.errorMessage = message
            win.ready = true
        }
        function onListing(folder, done) {
            win.errorMessage = ""
            if (win.location.toString() !== folder.toString()) {
                win.location = folder
                win.directory = decodeURIComponent(folder.toString().split("/").pop()) || "/"
                win.viewing = !!win.initialFile && !!win.current
                win.initialFile = ""
                pane.reset()
            }
            win.ready = done
            if (done) Qt.callLater(win.reveal)
        }
        function onDropOpened(single) {
            if (win.fullscreen && !single) win.toggleFullscreen()
            win.view(single)
            Qt.callLater(win.reveal)
        }
        function onReposition() { Qt.callLater(win.reveal) }
        function onRefreshed() { pane.revision++ }
    }
    function select(n, modifiers = 0) {
        if (!fileCount) return
        stopScroll()
        catalog.select(n, modifiers)
        reveal()
    }
    function view(v) {
        if (!current) return
        if (v && (!ready || catalog.sorting || catalog.selectionCount !== 1)) catalog.select(idx)
        pane.reset()
        viewing = v
        if (!v) Qt.callLater(win.reveal)
    }
    component LabelText: Text {
        color: win.textColor
        font.family: "Noto Sans"
        font.pixelSize: 14
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Chip: Rectangle {
        id: chip
        property string label
        property bool primary: false
        property string hint: ""
        ToolTip.text: hint
        ToolTip.visible: pointer.containsMouse && hint.length > 0
        ToolTip.delay: 650
        signal pressed()
        height: 30; width: Math.max(32,caption.implicitWidth+20)
        radius: 6
        opacity: enabled ? 1 : .48
        color: primary ? (pointer.containsMouse ? "#494949" : win.selection)
                       : (pointer.containsMouse ? "#f5f5f5" : "#e7e7e7")
        border.width: primary ? 0 : 1
        border.color: pointer.containsMouse ? "#909090" : win.outline
        LabelText {
            id: caption
            text: chip.label
            anchors.centerIn: parent
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: chip.primary ? win.lightText : win.textColor
        }
        MouseArea { id: pointer; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.pressed() }
    }
    Item {
        parent: win.fullscreen ? presentation.contentItem : win.contentItem
        enabled: !player.active
        focus: true
        Keys.onPressed: event => {
            if (win.current && !win.viewerBlocked &&
                    event.key === Qt.Key_Asterisk && event.modifiers === Qt.KeypadModifier) {
                pane.reset(true)
                event.accepted = true
            }
        }
        anchors.fill: parent
        FileActions {
            id: fileActions
            anchors.fill: parent
            catalog: win.catalog
            location: win.location
            available: win.ready && !!win.current
        }
        FileDrop {
            anchors.fill: parent
            z: 10
            catalog: win.catalog
            enabled: win.ready && !win.catalog.dragging && !fileActions.busy &&
                     !win.viewerBlocked
            onFailed: message => fileActions.fail(message)
        }
        Rectangle {
            id: header
            visible: !win.fullscreen
            width: parent.width; height: visible ? 42 : 0; color: win.toolbarGray
            Item {
                id: statusMark
                width: 24; height: 24
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                readonly property bool loading: !win.ready || pane.loading || fileActions.busy || win.catalog.sorting
                Row {
                    visible: !statusMark.loading
                    anchors.centerIn: parent
                    height: 21; spacing: 2
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: 5; height: 15; y: (2-index)*3
                            radius: 1.5; color: win.selection; opacity: .5+index*.25
                        }
                    }
                }
                Item {
                    anchors.fill: parent
                    visible: statusMark.loading
                    RotationAnimator on rotation {
                        from: 0; to: 360; duration: 850
                        loops: Animation.Infinite
                        running: statusMark.loading
                    }
                    Repeater {
                        model: 10
                        Item {
                            required property int index
                            anchors.fill: parent
                            rotation: index * 36
                            opacity: 0.19 + index * 0.09
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 1; width: 3; height: 5; radius: 1.5
                                color: win.selection
                            }
                        }
                    }
                }
            }
            Chip {
                id: openFolder
                anchors.left: statusMark.right; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                label: qsTr("Open folder"); hint: "Ctrl+O"
                onPressed: { chooser.currentFolder = win.location; chooser.open() }
            }
            Chip {
                id: gridButton
                visible: !win.viewing
                enabled: win.ready
                anchors.left: openFolder.right; anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                label: win.catalog.filter.length ? qsTr("View · %1 of %2 ▾").arg(win.fileCount).arg(win.catalog.totalCount) : qsTr("View ▾")
                hint: qsTr("Grid or table, sorting and filters")
                primary: gridOptions.visible || win.catalog.filter.length > 0
                onPressed: gridOptions.open()
            }
            Chip {
                id: folderButton
                visible: !win.viewing
                anchors.left: gridButton.right; anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                label: qsTr("Folders"); hint: qsTr("Folder panel · F9")
                primary: preferences.foldersOpen
                onPressed: win.toggleFolders()
            }
            Chip {
                id: slidesButton
                anchors.left: folderButton.visible ? folderButton.right : openFolder.right
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                label: win.width >= 1050 ? qsTr("Slideshow ▾") : "▷"
                enabled: win.canPlay
                primary: slideOptions.visible
                hint: qsTr("Slideshow · F8")
                onPressed: slideOptions.open()
            }
            SlideOptions {
                id: slideOptions
                x: slidesButton.x; y: header.height + 2
                settings: preferences
                selectionOnly: win.catalog.selectionCount > 1
                count: win.canPlay ? (selectionOnly ? win.catalog.selectionCount : win.fileCount) : 0
                onPlay: win.startSlides()
            }
            GridOptions {
                id: gridOptions
                x: gridButton.x; y: header.height + 2
                catalog: win.catalog
                settings: preferences
                languages: win.languages
                windowHeight: win.height
                columns: grid.columns
            }
            LabelText {
                id: pathLabel
                anchors.left: slidesButton.right; anchors.leftMargin: 14
                anchors.right: tools.left; anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: win.errorMessage || win.folderNotice || fileActions.status ||
                      (win.catalog.selectionCount > 1 ? qsTr("Files selected — %1").arg(win.catalog.selectionCount) :
                       win.current ? win.directory + "  /  " + win.current.name : win.directory)
                elide: Text.ElideMiddle
                font.pixelSize: 14
                font.weight: win.errorMessage ? Font.DemiBold : Font.Normal
            }
            Row {
                id: tools
                anchors.right: parent.right; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                Chip { label: "←"; hint: win.inTable ? qsTr("Previous file · ↑") : qsTr("Previous file · PgUp"); enabled: win.idx>0; onPressed: win.select(win.idx-1) }
                LabelText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.current ? (win.idx+1)+" / "+win.fileCount : "0 / 0"
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignHCenter
                    width: Math.max(62, 24 + win.fileCount.toString().length * 17)
                }
                Chip { label: "→"; hint: win.inTable ? qsTr("Next file · ↓") : qsTr("Next file · PgDn"); enabled: win.idx+1<win.fileCount; onPressed: win.select(win.idx+1) }
                Item { width: 3; height: 1 }
                Chip {
                    visible: pane.animated
                    label: pane.running ? "Ⅱ" : "▶"
                    hint: pane.running ? qsTr("Pause · Space") : qsTr("Play · Space")
                    onPressed: pane.togglePlayback()
                }
                Chip { label: "↶"; hint: qsTr("Rotate left · Shift+R"); enabled: !!win.current; onPressed: pane.rotateBy(-1) }
                Chip { label: "↷"; hint: qsTr("Rotate right · R"); enabled: !!win.current; onPressed: pane.rotateBy(1) }
                Chip { visible: win.viewing; label: "−"; hint: qsTr("Zoom out · −"); onPressed: pane.zoomBy(-1) }
                Chip {
                    visible: win.viewing
                    label: pane.fitted ? "100 %" : qsTr("Fit")
                    width: 82
                    hint: pane.fitted ? qsTr("Actual size · Num * or 1") : qsTr("Fit to window · 0")
                    onPressed: pane.reset(pane.fitted)
                }
                Chip { visible: win.viewing; label: "+"; hint: qsTr("Zoom in · +"); onPressed: pane.zoomBy(1) }
                Chip {
                    label: "ⓘ"; hint: qsTr("Properties and EXIF · I")
                    enabled: !!win.current; primary: win.infoOpen
                    onPressed: win.infoOpen = !win.infoOpen
                }
                Chip { label: "⛶"; hint: qsTr("Full screen · F11"); enabled: !!win.current; onPressed: win.toggleFullscreen() }
                Chip {
                    primary: true; enabled: !!win.current
                    label: win.viewing ? (preferences.tableMode ? qsTr("Table") : qsTr("Grid")) : qsTr("View image")
                    hint: win.viewing ? qsTr("Back to files · Esc") : qsTr("Open image · Enter")
                    onPressed: win.view(!win.viewing)
                }
            }
        }
        Loader {
            id: sidebar
            anchors { left: parent.left; top: header.bottom; bottom: parent.bottom }
            active: preferences.foldersOpen && !win.viewing && !win.fullscreen
            width: active ? Math.min(256, Math.round(parent.width*.24)) : 0
            sourceComponent: FolderPanel {
                catalog: win.catalog
                ready: win.ready
                onCloseRequested: win.toggleFolders()
            }
        }
        InfoPanel {
            id: info
            anchors { right: parent.right; top: header.bottom; bottom: parent.bottom }
            visible: win.infoOpen && !!win.current
            width: visible ? Math.min(288, Math.round(parent.width*.31)) : 0
            rows: pane.fields
            onCloseRequested: win.infoOpen = false
        }
        Rectangle {
            id: body
            color: win.color
            anchors { top: header.bottom; bottom: parent.bottom; left: sidebar.right; right: info.left }
            FileTable {
                id: table
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: detail.left }
                visible: win.inTable
                viewer: win
                catalog: win.catalog
                settings: preferences
                actions: fileActions
            }
            GridView {
                id: grid
                visible: !win.viewing && !win.inTable
                clip: true
                // Keep the same cell geometry when the scrollbar appears or disappears.
                readonly property int barWidth: 12
                readonly property bool needsScroll: contentHeight > height
                anchors { top: parent.top; topMargin: 4; bottom: parent.bottom }
                width: Math.max(0, detail.x - barWidth)
                x: needsScroll ? 0 : barWidth / 2
                readonly property int columns: Math.max(preferences.thumbStep === 4 ? 1 : 2,
                    Math.floor(width / [100, 140, 185, 245, 330][preferences.thumbStep]))
                onColumnsChanged: if (visible && win.ready) Qt.callLater(win.reveal)
                cellWidth: Math.max(1, Math.floor(width / columns))
                cellHeight: Math.floor((cellWidth-12)*0.63)+36
                model: visible ? win.catalog : null
                currentIndex: win.idx
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: FileScrollBar {
                    parent: body
                    visible: grid.visible && grid.needsScroll
                    x: grid.x + grid.width; y: grid.y
                    width: grid.barWidth; height: grid.height
                    onPressedChanged: if (pressed) {
                        wheelMotion.stop()
                        grid.cancelFlick()
                    }
                }
                onDraggingChanged: if (dragging) wheelMotion.stop()
                onVisibleChanged: if (!visible) wheelMotion.stop()
                onContentHeightChanged: wheelMotion.stop()
                onHeightChanged: wheelMotion.stop()
                delegate: Item {
                    id: tile
                    required property int index
                    required property string fileName
                    required property url fileUrl
                    width: grid.cellWidth; height: grid.cellHeight
                    Rectangle {
                        anchors.fill: parent; anchors.margins: 3
                        id: card
                        readonly property bool selected: win.catalog.selectionCount > 0 && win.catalog.isMarked(tile.index)
                        radius: 5
                        color: selected ? win.selection : hover.containsMouse ? "#ededed" : "#dcdcdc"
                        border.color: selected ? "#424242" : win.outline
                        border.width: selected ? 2 : 1
                        Image {
                            id: thumb
                            x: 4; y: 4; width: parent.width-8; height: parent.height-30
                            asynchronous: true; autoTransform: true
                            property int token: 0
                            property bool retried: false
                            cache: false
                            function requestImage(force) {
                                if (token) win.catalog.cancel(token)
                                token = win.catalog.request(tile.fileUrl, tile.index === win.idx, force)
                                if (!token) source = tile.fileUrl
                            }
                            Component.onCompleted: requestImage(false)
                            Component.onDestruction: if (token && win.catalog) win.catalog.cancel(token)
                            onStatusChanged: {
                                if (status === Image.Error && !retried) {
                                    retried = true
                                    requestImage(true)
                                }
                            }
                            Connections {
                                target: win.catalog
                                function onModified(row) {
                                    if (row !== tile.index) return
                                    thumb.retried = false
                                    thumb.requestImage(false)
                                }
                                function onResult(id, url, fallback) {
                                    if (thumb.token !== id) return
                                    thumb.token = 0
                                    if (fallback) thumb.retried = true
                                    thumb.source = ""
                                    thumb.source = url
                                }
                            }
                            sourceSize.width: 420
                            fillMode: Image.PreserveAspectCrop; clip: true
                        }
                        LabelText {
                            anchors.centerIn: thumb
                            text: qsTr("Read error")
                            visible: thumb.status === Image.Error
                            color: card.selected ? win.lightText : win.textColor
                        }
                        LabelText {
                            x: 7; y: parent.height-22; width: parent.width-14
                            text: tile.fileName
                            font.pixelSize: 13
                            color: card.selected ? win.lightText : win.textColor
                        }
                        Rectangle {
                            visible: card.selected && win.catalog.selectionCount > 1
                            anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: 7
                            width: 21; height: 21; radius: 11
                            border.color: "#eeeeee"
                            color: tile.index === win.idx ? "#303030" : "#606060"
                            LabelText { anchors.centerIn: parent; text: "✓"; color: "#ffffff" }
                        }
                        FilePointer {
                            id: hover
                            viewer: win
                            actions: fileActions
                            selected: card.selected
                            rowIndex: tile.index
                        }
                    }
                }
            }
            NumberAnimation {
                id: wheelMotion
                target: grid; property: "contentY"
                duration: 105
                easing.type: Easing.OutCubic
            }
            MouseArea {
                anchors.fill: grid
                visible: grid.visible
                acceptedButtons: Qt.NoButton
                scrollGestureEnabled: false
                onWheel: function(event) {
                    if (event.angleDelta.y && event.modifiers === Qt.ControlModifier) {
                        event.accepted = true
                        preferences.thumbStep = Math.max(0, Math.min(4, preferences.thumbStep + Math.sign(event.angleDelta.y)))
                        return
                    }
                    if (!event.angleDelta.y || event.modifiers !== Qt.NoModifier) {
                        event.accepted = false
                        return
                    }
                    event.accepted = true
                    // Accumulate rapid notches against the destination, not the current frame.
                    const start = wheelMotion.running ? wheelMotion.to : grid.contentY
                    const next = start - grid.cellHeight * event.angleDelta.y / 120
                    const end = grid.originY + Math.max(0, grid.contentHeight - grid.height)
                    wheelMotion.stop()
                    grid.cancelFlick()
                    wheelMotion.to = Math.max(grid.originY, Math.min(end, next))
                    wheelMotion.start()
                }
            }
            Rectangle {
                id: detail
                anchors.right: parent.right; height: parent.height
                width: {
                    if (win.viewing) return parent.width
                    const normal = Math.round(parent.width * .45)
                    if (!win.inTable) return normal
                    if (!win.current) return 0
                    // Keep all columns visible when possible, leaving at least a third for the photo.
                    return Math.min(normal, Math.max(Math.round(parent.width / 3), parent.width - table.minimumTableWidth))
                }
                color: win.imageBackground
                visible: !!win.current
                ZoomPane {
                    id: pane
                    preloadNeighbors: !win.inTable
                    anchors.fill: parent
                    catalog: win.catalog
                    showInfo: info.visible
                    suspended: player.active
                    fileUrl: win.current ? win.current.url : ""
                    onNavigate: steps => win.select(win.idx + steps)
                    onContextRequested: fileActions.start("menu")
                    onDoubleClicked: win.fullscreen ? win.toggleFullscreen() : win.view(!win.viewing)
                }
                LabelText {
                    anchors.centerIn: parent
                    visible: pane.failed
                    color: win.lightText
                    text: qsTr("Could not open this file")
                }
            }
            LabelText { anchors.centerIn: parent; visible: !win.current; text: !win.ready ? qsTr("Reading folder…") : win.catalog.filter.length ? qsTr("No matches. Change the filter in the View menu.") : qsTr("No supported images in this folder") }
        }
    }
    component ViewerKey: Shortcut {
        property bool available: true
        enabled: available && !win.viewerBlocked
        context: win.fullscreen ? Qt.ApplicationShortcut : Qt.WindowShortcut
    }
    ViewerKey { sequence: "F8"; available: win.canPlay; autoRepeat: false; onActivated: win.startSlides() }
    ViewerKey { sequence: "F9"; available: !win.fullscreen; autoRepeat: false; onActivated: win.toggleFolders() }
    ViewerKey { sequence: "Alt+Left"; available: !win.fullscreen && win.ready && win.catalog.navigation.back; onActivated: win.catalog.travel(-1) }
    ViewerKey { sequence: "Alt+Right"; available: !win.fullscreen && win.ready && win.catalog.navigation.forward; onActivated: win.catalog.travel(1) }
    ViewerKey { sequence: "Alt+Up"; available: !win.fullscreen && win.ready; onActivated: win.catalog.openFolder(win.catalog.navigation.parentPath) }
    ViewerKey { sequence: "Alt+Home"; available: !win.fullscreen && win.ready; onActivated: win.catalog.openFolder(win.catalog.navigation.home) }
    ViewerKey {
        sequence: "Ctrl+D"; available: !win.fullscreen && win.ready
        autoRepeat: false
        onActivated: {
            const nav = win.catalog.navigation
            const add = nav.favorites.indexOf(nav.path) < 0
            win.catalog.setFavorite(nav.path, add)
        }
    }
    ViewerKey { sequence: "Ctrl+1"; available: !win.viewing; onActivated: preferences.tableMode = false }
    ViewerKey { sequence: "Ctrl+2"; available: !win.viewing; onActivated: preferences.tableMode = true }
    ViewerKey { sequence: "Home"; available: win.inTable; onActivated: win.select(0) }
    ViewerKey { sequence: "End"; available: win.inTable; onActivated: win.select(win.fileCount-1) }
    ViewerKey { sequence: "Ctrl+A"; available: !win.viewing && win.ready; onActivated: win.catalog.selectAll() }
    ViewerKey { sequence: "Shift+Right"; available: !win.viewing; onActivated: win.select(win.idx+1, Qt.ShiftModifier) }
    ViewerKey { sequence: "Shift+Left"; available: !win.viewing; onActivated: win.select(win.idx-1, Qt.ShiftModifier) }
    ViewerKey { sequence: "Shift+Down"; available: !win.viewing; onActivated: win.select(win.idx+win.rowStep, Qt.ShiftModifier) }
    ViewerKey { sequence: "Shift+Up"; available: !win.viewing; onActivated: win.select(win.idx-win.rowStep, Qt.ShiftModifier) }
    ViewerKey { sequence: "F2"; autoRepeat: false; onActivated: fileActions.start("rename") }
    ViewerKey { sequence: "Ctrl+Shift+C"; autoRepeat: false; onActivated: fileActions.start("copy") }
    ViewerKey { sequence: "Ctrl+Shift+M"; autoRepeat: false; onActivated: fileActions.start("move") }
    ViewerKey { sequence: "Del"; autoRepeat: false; onActivated: fileActions.start("trash") }
    ViewerKey { sequence: "F5"; onActivated: win.rescan(false) }
    ViewerKey { sequence: "Shift+F5"; available: !!win.current; onActivated: win.rescan(true) }
    ViewerKey { sequence: "Ctrl+O"; onActivated: { chooser.currentFolder = win.location; chooser.open() } }
    ViewerKey { sequence: "Right"; onActivated: win.select(win.idx+1) }
    ViewerKey { sequence: "Left"; onActivated: win.select(win.idx-1) }
    ViewerKey { sequence: "Down"; onActivated: win.select(win.idx+win.rowStep) }
    ViewerKey { sequence: "Up"; onActivated: win.select(win.idx-win.rowStep) }
    ViewerKey { sequence: "PgDown"; onActivated: win.select(win.idx+(win.inTable ? table.pageStep : 1)) }
    ViewerKey { sequence: "PgUp"; onActivated: win.select(win.idx-(win.inTable ? table.pageStep : 1)) }
    ViewerKey { sequence: "Return"; onActivated: win.view(true) }
    ViewerKey { sequence: "Escape"; onActivated: win.handleEscape() }
    ViewerKey { sequence: "F11"; onActivated: win.toggleFullscreen() }
    ViewerKey { sequence: "R"; available: !!win.current; onActivated: pane.rotateBy(1) }
    ViewerKey { sequence: "Shift+R"; available: !!win.current; onActivated: pane.rotateBy(-1) }
    ViewerKey { sequence: "I"; available: !!win.current; onActivated: win.infoOpen = !win.infoOpen }
    ViewerKey { sequence: "Space"; available: pane.animated; onActivated: pane.togglePlayback() }
    ViewerKey { sequences: ["+", "=", "Ctrl++", "Ctrl+="]; onActivated: pane.zoomBy(1) }
    ViewerKey { sequences: ["-", "Ctrl+-"]; onActivated: pane.zoomBy(-1) }
    ViewerKey { sequences: ["0", "Ctrl+0"]; onActivated: pane.reset() }
    ViewerKey { sequence: "1"; available: win.viewing; onActivated: pane.reset(!pane.nativeSize || pane.target > 0) }
    ViewerKey { sequence: "Ctrl+Left"; onActivated: pane.panBy(64, 0) }
    ViewerKey { sequence: "Ctrl+Right"; onActivated: pane.panBy(-64, 0) }
    ViewerKey { sequence: "Ctrl+Up"; onActivated: pane.panBy(0, 64) }
    ViewerKey { sequence: "Ctrl+Down"; onActivated: pane.panBy(0, -64) }
    ViewerKey { sequence: "Ctrl+Q"; onActivated: win.close() }
}
