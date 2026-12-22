pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Popup {
    id: options
    required property var settings
    required property int count
    required property bool selectionOnly
    signal play()
    width: 318; padding: 16
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { radius: 8; color: "#eeeeee"; border.color: "#999999" }

    component Caption: Text {
        font.pixelSize: 14
        color: "#303030"
    }
    component Option: CheckBox {
        id: option
        height: 32
        width: 286
        leftPadding: 0
        font.pixelSize: 14
        palette.windowText: "#303030"
        palette.text: "#303030"
    }
    contentItem: Column {
        Shortcut { sequence: "F8"; enabled: options.visible && options.count > 1; autoRepeat: false; onActivated: options.play() }
        spacing: 6
        Caption { text: qsTr("Slideshow"); font.weight: Font.DemiBold; font.pixelSize: 17 }
        Caption {
            text: (options.selectionOnly ? qsTr("Files selected — %1") : qsTr("Files in view — %1")).arg(options.count)
            font.pixelSize: 13; color: "#555555"
        }
        Rectangle { width: parent.width; height: 1; color: "#cccccc" }
        Item {
            width: parent.width; height: 38
            Caption { text: qsTr("Interval (sec)"); anchors.verticalCenter: parent.verticalCenter }
            SpinBox {
                id: seconds
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 130; height: 32
                from: 1; to: 60
                value: options.settings.slideSeconds
                onValueModified: options.settings.slideSeconds = value
                Accessible.name: qsTr("Interval in seconds")
            }
        }
        Option {
            text: qsTr("Shuffle")
            checked: options.settings.slideRandom
            onToggled: options.settings.slideRandom = checked
        }
        Option {
            text: qsTr("Fade between slides")
            checked: options.settings.slideFade
            onToggled: options.settings.slideFade = checked
        }
        Option {
            text: qsTr("Repeat slideshow")
            checked: options.settings.slideLoop
            onToggled: options.settings.slideLoop = checked
        }
        Caption {
            text: qsTr("Space to pause    ·    Esc to exit")
            color: "#555555"; font.pixelSize: 13
        }
        Button {
            id: start
            width: parent.width; height: 34
            text: qsTr("Start slideshow   ·   F8")
            enabled: options.count > 1
            background: Rectangle { color: start.hovered ? "#404040" : "#606060"; radius: 5 }
            contentItem: Caption {
                text: start.text; color: "white"; horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            onClicked: options.play()
        }
    }
}
