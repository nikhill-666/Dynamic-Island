import QtQuick
import QtQuick.Controls

// Multi-line field for event descriptions and notes.
Rectangle {
    id: root

    property alias text: area.text
    property string placeholder: ""
    property int textPixelSize: 12
    property bool readOnly: false
    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color accentColor: theme.accent
    signal textEdited(string value)

    implicitHeight: 78
    color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.035)
    radius: Math.min(4, theme.radius)
    border.width: 1
    border.color: area.activeFocus
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.85)
        : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16)

    Behavior on border.color { ColorAnimation { duration: 120 } }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.top: parent.top
        anchors.topMargin: 9
        visible: area.text.length === 0
        text: root.placeholder
        color: theme.foreground
        opacity: 0.4
        font.family: root.mono
        font.pixelSize: root.textPixelSize
    }

    TextArea {
        id: area
        anchors.fill: parent
        anchors.margins: 6
        leftPadding: 4
        topPadding: 3
        rightPadding: 4
        bottomPadding: 3
        wrapMode: TextArea.Wrap
        background: null
        readOnly: root.readOnly
        color: theme.dark ? "#e6efef" : "#101617"
        selectionColor: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.45)
        selectedTextColor: theme.foreground
        font.family: root.mono
        font.pixelSize: root.textPixelSize
        selectByMouse: true

        onTextChanged: if (activeFocus) root.textEdited(text)
        onActiveFocusChanged: if (Window.window) Window.window.typing = activeFocus
    }
}
