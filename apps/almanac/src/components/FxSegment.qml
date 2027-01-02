import QtQuick

Rectangle {
    id: root

    property var options: []
    property var value
    signal selected(var value)

    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property color accentColor: theme.accent
    readonly property color fgColor: theme.foreground

    implicitHeight: 30
    radius: Math.min(4, theme.radius)
    color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.035)
    border.width: 1
    border.color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.14)

    Row {
        id: row
        anchors.fill: parent
        anchors.margins: 2
        spacing: 2

        Repeater {
            model: root.options

            delegate: Rectangle {
                id: option
                width: (row.width - (root.options.length - 1) * row.spacing) / Math.max(1, root.options.length)
                height: row.height
                radius: Math.min(3, theme.radius)
                color: root.value === modelData.value
                    ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, hover.hovered ? 0.26 : 0.18)
                    : (hover.hovered ? Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.08) : "transparent")
                border.width: root.value === modelData.value ? 1 : 0
                border.color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.65)

                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 8
                    text: (modelData.label || modelData.value).toUpperCase()
                    color: root.value === modelData.value ? accentColor : root.ink
                    opacity: root.value === modelData.value ? 1 : 0.66
                    font.family: "CaskaydiaMono Nerd Font"
                    font.pixelSize: 9
                    font.letterSpacing: 1.1
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                HoverHandler {
                    id: hover
                    cursorShape: Qt.PointingHandCursor
                }

                TapHandler {
                    onTapped: root.selected(modelData.value)
                }
            }
        }
    }
}
