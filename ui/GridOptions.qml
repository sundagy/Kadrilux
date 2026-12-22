pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Popup {
    id: options
    required property var languages
    required property int windowHeight
    required property var catalog
    required property var settings
    required property int columns
    width: 344
    padding: 14
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { radius: 8; color: "#eeeeee"; border.color: "#999999" }

    function update(formats) {
        catalog.setView(settings.orderKey, settings.descending, formats)
    }
    function toggle(ext) {
        const selected = catalog.filter.slice()
        const pos = selected.indexOf(ext)
        if (pos >= 0) selected.splice(pos, 1)
        else selected.push(ext)
        update(selected)
    }
    component Heading: Text {
        color: "#303030"
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }
    component Choice: Button {
        id: choice
        property bool chosen: false
        width: 155
        height: 31
        horizontalPadding: 10
        hoverEnabled: true
        background: Rectangle {
            radius: 5
            color: choice.chosen ? "#5b5b5b" : choice.hovered ? "#ffffff" : "#dfdfdf"
            border.width: choice.visualFocus ? 2 : 1
            border.color: choice.visualFocus ? "#222222" : choice.chosen ? "#4c4c4c" : "#c2c2c2"
        }
        contentItem: Text {
            text: choice.text
            color: choice.chosen ? "#ffffff" : "#303030"
            font.pixelSize: 13
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    contentItem: Column {
        spacing: 9
        Row {
            spacing: 6
            Choice {
                text: qsTr("Grid")
                chosen: !options.settings.tableMode
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Thumbnails · Ctrl+1")
                onClicked: options.settings.tableMode = false
            }
            Choice {
                text: qsTr("Table")
                chosen: options.settings.tableMode
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Details without thumbnails · Ctrl+2")
                onClicked: options.settings.tableMode = true
            }
        }
        Heading { text: qsTr("Sort by") }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: [0, 4, 1, 2, 3]
                Choice {
                    required property int modelData
                    text: [qsTr("Name"), qsTr("Date modified"), qsTr("File size"), qsTr("Resolution"), qsTr("Format")][modelData]
                    width: [86, 126, 155, 155, 92][modelData]
                    chosen: options.settings.orderKey === modelData
                    onClicked: {
                        options.settings.orderKey = modelData
                        options.update(options.catalog.filter)
                    }
                }
            }
        }
        Row {
            spacing: 6
            Repeater {
                model: [qsTr("↑  Ascending"), qsTr("↓  Descending")]
                Choice {
                    required property int index
                    required property string modelData
                    text: modelData
                    chosen: options.settings.descending === (index === 1)
                    onClicked: {
                        options.settings.descending = index === 1
                        options.update(options.catalog.filter)
                    }
                }
            }
        }
        Rectangle { width: parent.width; height: 1; color: "#cccccc" }
        Heading {
            visible: !options.settings.tableMode
            width: parent.width
            text: qsTr("Thumbnail size")
            Text {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Per row — %1").arg(options.columns)
                font.pixelSize: 13; color: "#505050"
            }
        }
        Row {
            visible: !options.settings.tableMode
            spacing: 6
            Choice { width: 31; text: "−"; enabled: options.settings.thumbStep > 0; onClicked: options.settings.thumbStep-- }
            Slider {
                id: sizeSlider
                from: 0; to: 4; stepSize: 1
                snapMode: Slider.SnapAlways
                value: options.settings.thumbStep
                onMoved: options.settings.thumbStep = Math.round(value)
                width: 242; height: 31
                Accessible.name: qsTr("Thumbnail size")
            }
            Choice { width: 31; text: "+"; enabled: options.settings.thumbStep < 4; onClicked: options.settings.thumbStep++ }
        }
        Rectangle { visible: !options.settings.tableMode; width: parent.width; height: 1; color: "#cccccc" }
        Heading { text: qsTr("Formats") }
        Flickable {
            width: parent.width
            height: Math.min(114, tags.implicitHeight, Math.max(34, options.windowHeight - 465))
            contentHeight: tags.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { width: 6 }
            Flow {
                id: tags
                width: parent.width - 8
                spacing: 6
                Choice {
                    text: qsTr("All · %1").arg(options.catalog.totalCount)
                    width: implicitContentWidth + 22
                    chosen: !options.catalog.filter.length
                    onClicked: options.update([])
                }
                Repeater {
                    model: options.catalog.formats
                    Choice {
                        required property var modelData
                        text: modelData.label + " · " + modelData.total
                        width: implicitContentWidth + 22
                        chosen: options.catalog.filter.indexOf(modelData.label) >= 0
                        onClicked: options.toggle(modelData.label)
                    }
                }
            }
        }
        Row {
            spacing: 6
            Choice {
                text: qsTr("Reset")
                onClicked: {
                    options.settings.thumbStep = 2
                    options.settings.orderKey = 0
                    options.settings.descending = false
                    options.update([])
                }
            }
            Choice { text: qsTr("Done"); onClicked: options.close() }
        }
        Row {
            spacing: 6
            Heading {
                text: qsTr("Language")
                anchors.verticalCenter: parent.verticalCenter
                width: 72
            }
            Repeater {
                model: ["system", "en", "ru"]
                Choice {
                    required property string modelData
                    text: modelData === "system" ? qsTr("System") :
                          modelData === "en" ? "English" : "Русский"
                    width: modelData === "system" ? 90 : 68
                    chosen: options.languages.choice === modelData
                    onClicked: options.languages.choice = modelData
                }
            }
        }
    }
}
