import QtQuick

Item {
    id: root

    property bool checked: false
    property bool interactive: true
    signal toggled()

    readonly property color accentColor: theme.accent
    readonly property color fgColor: theme.foreground

    width: 38
    height: 20

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: root.checked
            ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.34)
            : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.10)
        border.width: 1
        border.color: root.checked
            ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.85)
            : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.22)

        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on border.color { ColorAnimation { duration: 140 } }
    }

    Rectangle {
        id: knob
        width: 12
        height: 12
        radius: 6
        y: 4
        x: root.checked ? root.width - width - 4 : 4
        color: root.checked ? accentColor : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.55)

        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    Rectangle {
        anchors.centerIn: parent
        width: root.checked ? 22 : 0
        height: 22
        radius: 11
        color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.12)
        z: -1
        opacity: root.checked ? 1 : 0
        Behavior on width { NumberAnimation { duration: 150 } }
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }

    HoverHandler {
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    TapHandler {
        enabled: root.interactive
        onTapped: root.toggled()
    }
}
