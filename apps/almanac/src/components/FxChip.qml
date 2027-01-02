import QtQuick

// Small selectable pill, with an optional calendar colour dot. Used for the
// calendar filters and for picking the calendar an event lands in.
Rectangle {
    id: root

    property string label: ""
    property color dotColor: "transparent"
    property bool showDot: false
    property bool selected: false
    signal clicked()

    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color accentColor: theme.accent
    readonly property color fgColor: theme.foreground

    implicitWidth: chipRow.implicitWidth + 18
    implicitHeight: 26
    radius: height / 2
    color: selected
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, hover.hovered ? 0.26 : 0.16)
        : (hover.hovered ? Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.08) : "transparent")
    border.width: 1
    border.color: selected
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.72)
        : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16)
    opacity: enabled ? 1 : 0.4

    Behavior on color { ColorAnimation { duration: 110 } }

    Row {
        id: chipRow
        anchors.centerIn: parent
        spacing: 6

        Rectangle {
            visible: root.showDot
            width: 7
            height: 7
            radius: 4
            color: root.dotColor
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label.toUpperCase()
            color: root.selected ? root.accentColor : root.fgColor
            opacity: root.selected ? 1 : 0.72
            font.family: root.mono
            font.pixelSize: 9
            font.letterSpacing: 1.0
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        onTapped: root.clicked()
    }
}
