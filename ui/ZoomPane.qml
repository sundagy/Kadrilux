pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window

Item {
    id: pane
    required property var catalog
    required property url fileUrl
    readonly property bool loading: still.status === Image.Loading && !hasFrame
    readonly property bool failed: still.status === Image.Error
    readonly property bool hasFrame: displayedUrl !== "" && displayedUrl === fileUrl.toString()
    readonly property bool canPan: picture.width > width + .5 || picture.height > height + .5
    readonly property bool fitted: !nativeSize && target === 0
    signal navigate(int steps)
    signal doubleClicked()
    signal contextRequested()
    clip: true

    property int turns: 0
    readonly property bool sideways: turns % 2 !== 0
    property bool preloadNeighbors: true
    property bool showInfo: false
    property bool suspended: false
    property bool playbackPaused: false
    property var fields: []
    property int ticket: -1
    readonly property bool animated: movie.status === Image.Ready && movie.frameCount > 1
    readonly property bool running: movie.playing && !movie.paused
    function togglePlayback() {
        if (!animated) return
        if (!movie.playing) movie.playing = true
        else playbackPaused = !playbackPaused
    }
    function rotateBy(direction) {
        turns = (turns + direction + 4) % 4
        reset(nativeSize)
    }
    function inspect() {
        ticket = -1
        fields = []
        if (fileUrl.toString() && (showInfo || /\.(gif|webp)$/i.test(fileUrl.toString())))
            ticket = catalog.inspect(fileUrl, showInfo)
    }
    function refreshMedia() {
        movie.source = ""
        playbackPaused = false
        inspect()
    }
    onShowInfoChanged: inspect()
    onRevisionChanged: refreshMedia()
    Connections {
        target: pane.catalog
        function onInspected(id, frames, rows) {
            if (id !== pane.ticket) return
            pane.fields = rows
            if (frames > 1 && movie.source.toString() !== pane.fileUrl.toString()) {
                movie.source = pane.fileUrl
                movie.playing = true
            }
        }
    }

    property int revision: 0
    property string displayedUrl: ""
    property bool nativeSize: false
    // Zero lets the image track the viewport or the original pixel dimensions.
    property real target: 0
    property real manualWidth: 0
    property point focusPoint: Qt.point(.5, .5)
    property point offset: Qt.point(0, 0)
    onFileUrlChanged: {
        turns = 0
        refreshMedia()
        reset(nativeSize)
        // Do not decode a new file at the previous file's magnification.
        still.decodeWidth = still.targetWidth
    }

    function reset(native = false) {
        motion.stop()
        target = 0
        manualWidth = 0
        nativeSize = native
        focusPoint = Qt.point(.5, .5)
        offset = Qt.point(0, 0)
    }

    function zoomBy(steps, px = width/2, py = height/2) {
        if (!hasFrame || picture.width <= 0 || !steps) return
        const base = target || picture.width
        const limit = Math.max(picture.fitWidth * 32, picture.naturalWidth * 2)
        const next = Math.max(picture.fitWidth / 10, Math.min(limit, base * Math.pow(1.25, steps)))
        if (Math.abs(next - base) < .001) return
        motion.stop()
        // Pin the same point of the image to the cursor throughout the animation.
        const w = picture.width
        const h = picture.height
        const fx = (px - picture.x) / w
        const fy = (py - picture.y) / h
        focusPoint = Qt.point(fx, fy)
        offset = Qt.point(px - width/2, py - height/2)
        manualWidth = w
        target = next
        motion.from = w
        motion.to = next
        motion.start()
    }

    function panBy(dx, dy) {
        if (!canPan) return
        const x = picture.x + dx + (picture.width - width)/2
        const y = picture.y + dy + (picture.height - height)/2
        focusPoint = Qt.point(.5, .5)
        offset = Qt.point(x, y)
    }

    function position(view, extent, point, shift) {
        if (extent <= view) return (view - extent)/2
        return Math.max(view - extent, Math.min(0, view/2 + shift - point * extent))
    }

    NumberAnimation {
        id: motion
        target: pane; property: "manualWidth"
        duration: 120
        easing.type: Easing.OutCubic
    }

    // Zoom and pan use the bounds after rotation. Both renderers share the transform.
    Item {
        id: picture
        readonly property real sourceWidth: pane.sideways ? still.implicitHeight : still.implicitWidth
        readonly property real sourceHeight: pane.sideways ? still.implicitWidth : still.implicitHeight
        readonly property real naturalWidth: sourceWidth / Screen.devicePixelRatio
        readonly property real aspect: sourceWidth > 0 ? sourceHeight / sourceWidth : 1
        readonly property real fitWidth: Math.min(naturalWidth, pane.width, pane.height / aspect)
        width: pane.manualWidth || (pane.nativeSize ? naturalWidth : fitWidth)
        height: width * aspect
        x: pane.position(pane.width, width, pane.focusPoint.x, pane.offset.x)
        y: pane.position(pane.height, height, pane.focusPoint.y, pane.offset.y)

        Item {
            width: pane.sideways ? picture.height : picture.width
            height: pane.sideways ? picture.width : picture.height
            x: (picture.width - width) / 2
            y: (picture.height - height) / 2
            rotation: pane.turns * 90
            Image {
                id: still
                anchors.fill: parent
                smooth: pane.fitted
                visible: !pane.animated
                // Animate the existing texture. Request more detail only after input settles.
                readonly property int targetWidth: {
                    const extent = pane.sideways ? pane.height : pane.width
                    const zoom = pane.sideways ? pane.target * picture.aspect : pane.target
                    return Math.max(1, Math.ceil(Math.max(extent, zoom) * Screen.devicePixelRatio))
                }
                property int decodeWidth: 0
                readonly property int requestWidth: pane.nativeSize ? 0 : (decodeWidth || targetWidth)
                source: {
                    // A change on disk must reload even when the file URL is identical.
                    const refresh = pane.revision
                    return pane.fileUrl.toString() ? pane.catalog.displaySource(pane.fileUrl, requestWidth) : ""
                }
                asynchronous: true
                retainWhileLoading: true
                cache: false
                Component.onCompleted: decodeWidth = targetWidth
                onTargetWidthChanged: resizeDelay.restart()
                Timer {
                    id: resizeDelay
                    interval: 160
                    onTriggered: {
                        // A smaller result than requested means the original is already loaded.
                        if (still.status === Image.Ready && still.implicitWidth < still.decodeWidth
                                && still.implicitWidth <= still.targetWidth) return
                        still.decodeWidth = still.targetWidth
                    }
                }
                Timer {
                    id: idle
                    interval: 260
                    onTriggered: {
                        if (pane.preloadNeighbors && pane.fitted && still.status === Image.Ready)
                            pane.catalog.preload(still.requestWidth)
                    }
                }
                onStatusChanged: {
                    idle.stop()
                    if (status === Image.Ready) {
                        pane.displayedUrl = pane.fileUrl.toString()
                        idle.start()
                    }
                    if (status === Image.Error || status === Image.Null) pane.displayedUrl = ""
                }
            }
            AnimatedImage {
                id: movie
                paused: pane.suspended || pane.playbackPaused
                anchors.fill: parent
                visible: pane.animated && pane.hasFrame
                smooth: pane.fitted
                cache: false
                asynchronous: true
            }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        cursorShape: !pane.canPan ? Qt.ArrowCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property point previous
        property real remainder: 0
        onPressed: mouse => previous = Qt.point(mouse.x, mouse.y)
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton)) return
            pane.panBy(mouse.x - previous.x, mouse.y - previous.y)
            previous = Qt.point(mouse.x, mouse.y)
        }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) pane.contextRequested()
        }
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton) pane.doubleClicked()
        }
        onWheel: event => {
            const delta = event.angleDelta.y || event.pixelDelta.y
            if (delta && event.modifiers === Qt.ControlModifier) {
                remainder = 0
                pane.zoomBy(delta / 120, event.x, event.y)
                event.accepted = true
                return
            }
            if (!delta || event.modifiers !== Qt.NoModifier) {
                event.accepted = false
                return
            }
            event.accepted = true
            if (delta * remainder < 0) remainder = 0
            remainder += delta
            const steps = Math.trunc(remainder / 120)
            remainder -= steps * 120
            if (steps) pane.navigate(-steps)
            wheelReset.restart()
        }
        Timer {
            id: wheelReset
            interval: 300
            onTriggered: pointer.remainder = 0
        }
    }
}
