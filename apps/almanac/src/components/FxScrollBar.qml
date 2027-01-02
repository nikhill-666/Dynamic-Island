import QtQuick
import QtQuick.Controls

ScrollBar {
    id: bar
    policy: ScrollBar.AsNeeded

    readonly property color fgColor: theme.foreground

    contentItem: Rectangle {
        implicitWidth: 4
        radius: 2
        color: Qt.rgba(bar.fgColor.r, bar.fgColor.g, bar.fgColor.b, bar.pressed ? 0.65 : 0.28)
    }
}
