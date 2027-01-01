import QtQuick
import qs.Commons
import qs.Commons as Commons

// Small pill-shaped action button for the timer card. Primary actions carry
// the accent; quiet actions stay on the popup foreground. `active` marks the
// keyboard-selected preset.
Item {
  id: root

  property string text: ""
  property bool primary: false
  property bool active: false

  signal clicked()

  implicitWidth: label.implicitWidth + Style.space(26)
  implicitHeight: Style.space(36)
  opacity: enabled ? 1 : 0.42
  scale: mouse.pressed ? 0.97 : 1

  Behavior on scale {
    NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic }
  }

  readonly property color tone: root.primary ? Commons.Color.accent : Commons.Color.popups.text

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: {
      if (!root.enabled) return Util.alpha(root.tone, 0.05)
      if (root.primary) return Util.alpha(root.tone, mouse.containsMouse || root.active ? 0.22 : 0.14)
      return Util.alpha(root.tone, mouse.containsMouse || root.active ? 0.12 : 0.05)
    }
    border.width: Math.max(1, Style.space(1))
    border.color: {
      if (!root.enabled) return Util.alpha(root.tone, 0.14)
      if (root.active) return Util.alpha(root.tone, 0.85)
      return Util.alpha(root.tone, mouse.containsMouse ? 0.55 : (root.primary ? 0.5 : 0.2))
    }
  }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.text
    color: root.tone
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
    font.bold: root.primary || root.active
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    enabled: root.enabled
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
