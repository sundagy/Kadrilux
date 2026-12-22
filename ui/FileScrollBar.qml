pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar
    policy: T.ScrollBar.AlwaysOn
    interactive: true
    hoverEnabled: true
    padding: 2
    minimumSize: Math.min(1, 28 / Math.max(1, vertical ? availableHeight : availableWidth))
    background: Rectangle { color: "#d7d7d7" }
    contentItem: Rectangle {
        radius: 5
        color: bar.pressed ? "#424242" : bar.hovered ? "#606060" : "#828282"
    }
}
