pragma ComponentBehavior: Bound
import QtQuick

DropArea {
    id: area
    required property var catalog
    signal failed(string message)
    keys: ["text/uri-list"]
    readonly property bool copying: drag.y >= height * 0.72
    onEntered: event => {
        if (!(event.supportedActions & Qt.CopyAction)) event.accepted = false
        else event.accept(Qt.CopyAction)
    }
    onPositionChanged: event => event.accept(Qt.CopyAction)
    onDropped: event => {
        const error = catalog.acceptDrop(event.urls, event.y >= height * 0.72)
        if (error) {
            event.accepted = false
            failed(error)
        } else {
            // Dolphin must never delete its sources after an import or open.
            event.accept(Qt.CopyAction)
        }
    }
    component Zone: Rectangle {
        id: zone
        required property string caption
        required property bool active
        visible: area.containsDrag
        color: active ? "#dd414141" : "#b0202020"
        border.width: active ? 2 : 1
        border.color: active ? "#ffffff" : "#999999"
        radius: 8
        Text {
            anchors.centerIn: parent
            color: "#ffffff"
            font.pixelSize: 18
            font.weight: Font.DemiBold
            text: zone.caption
        }
    }
    Zone {
        x: 8; y: 8; width: area.width-16; height: area.height*0.72-12
        caption: qsTr("Open images or a folder")
        active: !area.copying
    }
    Zone {
        x: 8; y: area.height*0.72+4; width: area.width-16; height: area.height-y-8
        caption: qsTr("Copy images to the current folder…")
        active: area.copying
    }
}
