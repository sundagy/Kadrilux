pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Popup {
    id: options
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
                text: "Сетка"
                chosen: !options.settings.tableMode
                ToolTip.visible: hovered
                ToolTip.text: "Миниатюры · Ctrl+1"
                onClicked: options.settings.tableMode = false
            }
            Choice {
                text: "Таблица"
                chosen: options.settings.tableMode
                ToolTip.visible: hovered
                ToolTip.text: "Подробности без миниатюр · Ctrl+2"
                onClicked: options.settings.tableMode = true
            }
        }
        Heading { text: "Сортировка" }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: [0, 4, 1, 2, 3]
                Choice {
                    required property int modelData
                    text: ["Имя", "Дата изменения", "Размер файла", "Разрешение", "Формат"][modelData]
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
                model: ["↑  По возрастанию", "↓  По убыванию"]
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
            text: "Размер миниатюр"
            Text {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: "В ряду — " + options.columns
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
                Accessible.name: "Размер миниатюр"
            }
            Choice { width: 31; text: "+"; enabled: options.settings.thumbStep < 4; onClicked: options.settings.thumbStep++ }
        }
        Rectangle { visible: !options.settings.tableMode; width: parent.width; height: 1; color: "#cccccc" }
        Heading { text: "Форматы" }
        Flickable {
            width: parent.width
            height: Math.min(114, tags.implicitHeight)
            contentHeight: tags.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { width: 6 }
            Flow {
                id: tags
                width: parent.width - 8
                spacing: 6
                Choice {
                    text: "Все · " + options.catalog.totalCount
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
                text: "Сбросить"
                onClicked: {
                    options.settings.thumbStep = 2
                    options.settings.orderKey = 0
                    options.settings.descending = false
                    options.update([])
                }
            }
            Choice { text: "Готово"; onClicked: options.close() }
        }
    }
}
