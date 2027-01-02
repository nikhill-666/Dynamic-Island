import QtQuick
import QtQuick.Controls

// Square glyph button for the header and the agenda rail.
Rectangle {
    id: root

    property string icon: ""
    property string tip: ""
    property bool primary: false
    property bool danger: false
    property int glyphSize: 14
    property int cellSize: 34
    signal clicked()

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color accentColor: theme.accent
    readonly property color fgColor: theme.foreground

    implicitWidth: cellSize
    implicitHeight: cellSize
    enabled: true
    opacity: enabled ? 1 : 0.35
    radius: Math.min(4, theme.radius)
    color: primary
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, hover.hovered ? 0.30 : 0.18)
        : (hover.hovered ? Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.09) : "transparent")
    border.width: 1
    border.color: primary
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.9)
        : (danger ? Qt.rgba(0.88, 0.42, 0.46, 0.7)
                  : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, hover.hovered ? 0.22 : 0.13))

    Behavior on color { ColorAnimation { duration: 110 } }

    Text {
        anchors.centerIn: parent
        text: root.icon
        color: root.danger ? "#e06c75" : (root.primary ? root.accentColor : (theme.dark ? "#e6efef" : "#101617"))
        font.family: root.mono
        font.pixelSize: root.glyphSize
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        onTapped: root.clicked()
    }

    ToolTip.visible: root.tip.length > 0 && hover.hovered
    ToolTip.text: root.tip
    ToolTip.delay: 550
}
