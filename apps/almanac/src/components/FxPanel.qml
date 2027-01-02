import QtQuick

Rectangle {
    id: root

    property int padding: 0
    default property alias content: contentItem.data

    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property color fgColor: theme.foreground
    readonly property color bgColor: theme.background
    readonly property color panelColor: theme.dark
        ? Qt.rgba(bgColor.r + (1 - bgColor.r) * 0.055,
                  bgColor.g + (1 - bgColor.g) * 0.055,
                  bgColor.b + (1 - bgColor.b) * 0.055, 0.94)
        : Qt.rgba(bgColor.r * 0.985, bgColor.g * 0.985, bgColor.b * 0.985, 0.98)

    color: panelColor
    border.width: 1
    border.color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.14)
    radius: theme.radius
    clip: true

    Item {
        id: contentItem
        anchors.fill: parent
        anchors.margins: root.padding
    }
}
