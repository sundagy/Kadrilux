pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls

Rectangle {
    id: show
    required property var catalog
    required property var settings
    required property color backdrop
    signal finished()
    signal quitRequested()
    color: backdrop
    focus: true

    // A round contains each path once. Keep adjacent rounds for manual navigation.
    property var slides: []
    property var previousRound: null
    property var nextRound: null
    property int position: -1
    property int requested: 0
    property int direction: 1
    property int errors: 0
    property bool paused: false
    property bool waiting: false
    property bool controlsVisible: true
    property string problem: ""
    property real mix: 0
    property SlideFrame front: null
    readonly property SlideFrame spare: front === first ? second : first
    readonly property int count: slides.length
    readonly property bool canBack: position > 0 || settings.slideLoop
    readonly property bool canNext: position + 1 < count || settings.slideLoop

    function shuffle(list, fixedFirst) {
        const start = fixedFirst ? 1 : 0
        for (let i = list.length - 1; i > start; --i) {
            const j = start + Math.floor(Math.random() * (i - start + 1))
            const item = list[i]
            list[i] = list[j]
            list[j] = item
        }
    }
    function begin() {
        const files = catalog.slideFiles().slice()
        if (files.length < 2) {
            finished()
            return
        }
        if (settings.slideRandom) shuffle(files, true)
        slides = files
        hideControls.restart()
        request(0)
    }
    function roundFor(index) {
        if (index >= count) {
            if (!nextRound) {
                const list = settings.slideRandom ? slides.slice() : slides
                if (settings.slideRandom) {
                    shuffle(list, false)
                    if (list[0].toString() === slides[count-1].toString()) {
                        const other = list[1]
                        list[1] = list[0]
                        list[0] = other
                    }
                }
                nextRound = list
            }
            return nextRound
        }
        return index < 0 && previousRound ? previousRound : slides
    }
    function prepare(index) {
        spare.path = roundFor(index)[(index + count) % count]
    }
    function request(index) {
        clock.stop()
        requested = index
        waiting = true
        prepare(index)
        // The preloaded image might already be ready.
        Qt.callLater(tryShow)
    }
    function advance(step) {
        if (fade.running || !front) return
        if (step < 0 && !canBack) return
        if (step > 0 && !canNext) {
            finished()
            return
        }
        errors = 0
        problem = ""
        direction = step
        request(position + step)
    }
    function tryShow() {
        if (!waiting || fade.running) return
        if (spare.status === Image.Error) {
            ++errors
            const next = requested + direction
            if (errors >= count - (front ? 1 : 0) ||
                    (!settings.slideLoop && (next < 0 || next >= count))) {
                waiting = false
                paused = true
                problem = front ? qsTr("No other images available") : qsTr("Could not open the images")
                return
            }
            request(next)
            return
        }
        if (spare.status !== Image.Ready) return
        waiting = false
        if (front && settings.slideFade) fade.start()
        else commit()
    }
    function commit() {
        if (requested >= count) {
            previousRound = slides
            slides = nextRound
            nextRound = null
        } else if (requested < 0 && previousRound) {
            nextRound = slides
            slides = previousRound
            previousRound = null
        }
        position = (requested + count) % count
        front = spare
        mix = 0
        errors = 0
        // Leave the displayed frame untouched until the next decode finishes.
        if (canNext) prepare(position + 1)
        else spare.path = ""
        if (!paused) clock.restart()
    }
    function togglePause() {
        if (!front) return
        paused = !paused
        if (paused) {
            clock.stop()
            waiting = false
        } else {
            problem = ""
            if (!fade.running) clock.restart()
            reveal()
        }
    }
    function reveal() {
        controlsVisible = true
        hideControls.restart()
    }
    Timer {
        id: clock
        interval: Math.max(1,show.settings.slideSeconds) * 1000
        onTriggered: show.advance(1)
    }
    Timer { id: hideControls; interval: 1800; onTriggered: show.controlsVisible = false }
    NumberAnimation {
        id: fade
        target: show; property: "mix"
        from: 0; to: 1; duration: 250
        easing.type: Easing.InOutSine
        onFinished: show.commit()
    }

    component SlideFrame: Rectangle {
        id: frame
        property url path
        readonly property bool movie: /\.(gif|webp)$/i.test(path.toString())
        readonly property int status: movie ? animation.status : still.status
        readonly property bool current: show.front === frame
        anchors.fill: parent
        color: show.backdrop
        z: current ? 0 : 1
        opacity: current ? 1 : show.mix
        // Composite the background and image as one during a crossfade.
        layer.enabled: !current && fade.running
        onStatusChanged: if (!current) Qt.callLater(show.tryShow)
        Image {
            id: still
            anchors.centerIn: parent
            width: Math.min(frame.width, implicitWidth / Screen.devicePixelRatio)
            height: Math.min(frame.height, implicitHeight / Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            retainWhileLoading: true
            cache: false
            source: frame.width > 0 && !frame.movie && frame.path.toString() ?
                    show.catalog.displaySource(frame.path, Math.ceil(frame.width * Screen.devicePixelRatio), true) : ""
        }
        AnimatedImage {
            id: animation
            anchors.centerIn: parent
            width: Math.min(frame.width, implicitWidth / Screen.devicePixelRatio)
            height: Math.min(frame.height, implicitHeight / Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            source: frame.movie ? frame.path : ""
            paused: show.paused || (!frame.current && !fade.running)
        }
    }
    SlideFrame { id: first }
    SlideFrame { id: second }

    MouseArea {
        anchors.fill: parent
        z: 2
        hoverEnabled: true
        cursorShape: bar.visible ? Qt.ArrowCursor : Qt.BlankCursor
        onPositionChanged: show.reveal()
        onClicked: show.togglePause()
        onWheel: event => {
            if (event.angleDelta.y) show.advance(event.angleDelta.y > 0 ? -1 : 1)
        }
    }
    component Control: Button {
        id: control
        height: 32; width: 36
        background: Rectangle {
            radius: 5
            color: control.hovered ? "#666666" : "transparent"
        }
        contentItem: Text {
            text: control.text
            color: control.enabled ? "#ffffff" : "#888888"
            font.pixelSize: 17
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        onClicked: show.reveal()
    }
    Rectangle {
        id: bar
        z: 3
        visible: show.controlsVisible || show.paused || hover.hovered
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 20
        width: Math.min(540,show.width-24); height: 46; radius: 9
        color: "#e52c2c2c"
        HoverHandler { id: hover }
        Row {
            id: buttons
            x: 8; y: 7; spacing: 2
            Control { text: "←"; enabled: show.canBack; Accessible.name: qsTr("Previous slide"); onClicked: show.advance(-1) }
            Control { text: show.paused ? "▶" : "Ⅱ"; Accessible.name: show.paused ? qsTr("Resume") : qsTr("Pause"); onClicked: show.togglePause() }
            Control { text: "→"; enabled: show.canNext; Accessible.name: qsTr("Next slide"); onClicked: show.advance(1) }
        }
        Text {
            anchors { left: buttons.right; leftMargin: 12; right: stop.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            color: "#ffffff"; font.pixelSize: 14
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            text: show.problem || (show.position < 0 ? qsTr("Loading…") :
                  (show.position+1) + " / " + show.count + "    " +
                  decodeURIComponent(show.slides[show.position].toString().split("/").pop()))
        }
        Control {
            id: stop
            anchors.right: parent.right; anchors.rightMargin: 8; y: 7
            text: "×"; Accessible.name: qsTr("End slideshow")
            onClicked: show.finished()
        }
    }
    component SlideKey: Shortcut { context: Qt.ApplicationShortcut; autoRepeat: false }
    SlideKey { sequences: ["Escape", "F8", "F11"]; onActivated: show.finished() }
    SlideKey { sequence: "Ctrl+Q"; onActivated: show.quitRequested() }
    SlideKey { sequence: "Space"; onActivated: show.togglePause() }
    SlideKey { sequences: ["Left", "PgUp", "Up"]; onActivated: show.advance(-1) }
    SlideKey { sequences: ["Right", "PgDown", "Down"]; onActivated: show.advance(1) }
}
