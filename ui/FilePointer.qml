pragma ComponentBehavior: Bound
import QtQuick

MouseArea {
    id: pointer
    required property var viewer
    required property var actions
    required property bool selected
    required property int rowIndex
    hoverEnabled: true; anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    property point origin
    property bool dragged: false
    preventStealing: true
    onPressed: mouse => {
        dragged = false
        origin = Qt.point(mouse.x, mouse.y)
        viewer.stopScroll()
    }
    onPositionChanged: mouse => {
        if (dragged || !(pressedButtons & Qt.LeftButton) || !pointer.viewer.ready || pointer.actions.busy) return
        if (Math.abs(mouse.x-origin.x) + Math.abs(mouse.y-origin.y) < Application.styleHints.startDragDistance) return
        dragged = true
        if (!pointer.selected) pointer.viewer.select(pointer.rowIndex, mouse.modifiers)
        pointer.viewer.catalog.dragFiles(pointer.viewer)
    }
    onClicked: mouse => {
        if (dragged) return
        if (mouse.button === Qt.RightButton) {
            if (!pointer.selected) pointer.viewer.select(pointer.rowIndex)
            pointer.actions.start("menu")
        } else pointer.viewer.select(pointer.rowIndex, mouse.modifiers)
    }
    onDoubleClicked: mouse => {
        if (mouse.button === Qt.LeftButton && mouse.modifiers === Qt.NoModifier) {
            pointer.viewer.select(pointer.rowIndex)
            pointer.viewer.view(true)
        }
    }
}
