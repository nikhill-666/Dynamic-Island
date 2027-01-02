import QtQuick

Item {
    id: root

    property real value: 0
    property real from: 0
    property real to: 100
    property real step: 1
    property color trackColor: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.14)
    signal moved(real value)

    readonly property color accentColor: theme.accent
    readonly property color fgColor: theme.foreground

    implicitHeight: 22

    readonly property real usable: Math.max(1, width - 16)
    readonly property real ratio: Math.max(0, Math.min(1, (value - from) / Math.max(0.0001, to - from)))

    Rectangle {
        id: track
        x: 8
        width: parent.usable
        height: 2
        anchors.verticalCenter: parent.verticalCenter
        color: root.trackColor
    }

    Rectangle {
        width: knob.x + knob.width / 2 - track.x
        height: 2
        x: track.x
        anchors.verticalCenter: parent.verticalCenter
        color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.75)
    }

    Rectangle {
        id: knob
        width: 10
        height: 10
        radius: 5
        x: track.x + root.ratio * (track.width - width)
        anchors.verticalCenter: parent.verticalCenter
        color: hover.hovered || area.pressed ? accentColor : Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.9)
        border.width: 1
        border.color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.9)

        Behavior on color { ColorAnimation { duration: 100 } }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }

    MouseArea {
        id: area
        anchors.fill: parent
        onPressed: root.commit(mouse.x)
        onPositionChanged: if (pressed) root.commit(mouse.x)
    }

    function commit(px) {
        var t = (px - 8) / usable;
        t = Math.max(0, Math.min(1, t));
        var next = root.from + t * (root.to - root.from);
        if (root.step > 0)
            next = Math.round(next / root.step) * root.step;
        next = Math.max(root.from, Math.min(root.to, next));
        if (next !== root.value)
            root.moved(next);
    }
}
