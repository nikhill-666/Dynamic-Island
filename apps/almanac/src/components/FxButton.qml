import QtQuick

Rectangle {
    id: root

    property string label: ""
    property bool primary: false
    property bool compact: false
    property bool danger: false
    signal clicked()

    readonly property color ink: theme.dark ? "#e6efef" : "#101617"
    readonly property color accent: theme.accent
    readonly property color fgColor: theme.foreground
    readonly property color lineColor: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.22)

    implicitWidth: labelText.implicitWidth + (compact ? 22 : 34)
    implicitHeight: compact ? 28 : 36
    opacity: enabled ? 1 : 0.4
    radius: Math.min(4, theme.radius)
    color: primary
        ? Qt.rgba(accent.r, accent.g, accent.b, hover.hovered ? 0.28 : 0.17)
        : (hover.hovered ? Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.08) : "transparent")
    border.width: 1
    border.color: primary ? accent : (danger ? "#e06c75" : lineColor)

    Behavior on color { ColorAnimation { duration: 120 } }

    Text {
        id: labelText
        anchors.centerIn: parent
        text: root.label.toUpperCase()
        color: root.danger ? "#e06c75" : (root.primary ? root.accent : root.ink)
        font.family: "CaskaydiaMono Nerd Font"
        font.pixelSize: root.compact ? 9 : 10
        font.letterSpacing: root.compact ? 1.1 : 1.5
        font.bold: root.primary
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        onTapped: root.clicked()
    }
}
