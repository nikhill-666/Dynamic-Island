import QtQuick
import QtQuick.Controls

// Single-line field, drawn in the same hairline-and-tint language as the
// panels around it. Focus is the only thing that changes its border colour.
Rectangle {
    id: root

    property alias text: input.text
    property alias input: input
    property string placeholder: ""
    property int echoMode: TextInput.Normal
    property bool readOnly: false
    property int textPixelSize: 12
    readonly property string mono: "CaskaydiaMono Nerd Font Mono"
    readonly property color fgColor: theme.foreground
    readonly property color accentColor: theme.accent
    readonly property bool editing: input.activeFocus
    signal accepted()
    signal textEdited(string value)

    implicitHeight: 36
    color: Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.035)
    radius: Math.min(4, theme.radius)
    border.width: 1
    border.color: input.activeFocus
        ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.85)
        : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16)

    Behavior on border.color { ColorAnimation { duration: 120 } }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text.length === 0
        text: root.placeholder
        color: theme.foreground
        opacity: 0.4
        font.family: root.mono
        font.pixelSize: root.textPixelSize
        elide: Text.ElideRight
    }

    TextInput {
        id: input
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        readOnly: root.readOnly
        echoMode: root.echoMode
        color: theme.dark ? "#e6efef" : "#101617"
        selectionColor: Qt.rgba(accentColor.r, accentColor.g, accentColor.b, 0.45)
        selectedTextColor: theme.foreground
        font.family: root.mono
        font.pixelSize: root.textPixelSize
        selectByMouse: true

        onAccepted: root.accepted()
        onTextEdited: root.textEdited(text)
        onActiveFocusChanged: if (Window.window) Window.window.typing = activeFocus
    }
}
