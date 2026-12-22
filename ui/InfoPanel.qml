pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: panel
    required property var rows
    signal closeRequested()
    color: "#dedede"
    onRowsChanged: list.positionViewAtBeginning()
    component Caption: Text {
        font.family: "Noto Sans"
        font.pixelSize: 13
        color: "#333333"
        textFormat: Text.PlainText
    }
    Caption {
        x: 16; y: 13
        text: qsTr("Properties")
        font.pixelSize: 16
        font.weight: Font.DemiBold
    }
    Rectangle {
        anchors.right: parent.right; anchors.rightMargin: 8
        y: 8; width: 28; height: 28; radius: 5
        color: closeButton.containsMouse ? "#c4c4c4" : "transparent"
        Caption { anchors.centerIn: parent; text: "×"; font.pixelSize: 19 }
        MouseArea {
            id: closeButton
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.closeRequested()
        }
    }
    Rectangle { width: parent.width; height: 1; y: 44; color: "#bebebe" }
    ListView {
        id: list
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.topMargin: 45
        topMargin: 12; bottomMargin: 12
        clip: true
        model: panel.rows
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { width: 7 }
        delegate: Column {
            required property var modelData
            width: list.width - 16
            spacing: 2
            bottomPadding: 11
            Caption {
                visible: text.length > 0
                text: parent.modelData.label
                color: parent.modelData.value ? "#585858" : "#292929"
                font.pixelSize: parent.modelData.value ? 12 : 15
                font.weight: parent.modelData.value ? Font.Normal : Font.DemiBold
            }
            Caption {
                width: parent.width
                text: parent.modelData.value
                visible: text.length > 0
                font.weight: Font.Medium
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
        }
    }
    Caption {
        anchors.centerIn: parent
        visible: !panel.rows.length
        text: qsTr("Reading metadata…")
    }
}
