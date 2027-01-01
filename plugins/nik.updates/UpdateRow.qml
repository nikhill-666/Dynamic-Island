import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// One package row. It is a read-out, not a button: hover only lifts the
// background so the eye can follow a long version string across the row.
Rectangle {
  id: root

  required property var entry
  property bool aur: false

  readonly property string pkg:
    entry && entry.name !== undefined ? String(entry.name) : ""
  readonly property string fromVersion:
    entry && entry.from !== undefined ? String(entry.from) : ""
  readonly property string toVersion:
    entry && entry.to !== undefined ? String(entry.to) : ""

  width: parent ? parent.width : 0
  height: Style.space(38)
  radius: Style.cornerRadius
  color: hover.hovered
    ? Util.alpha(Commons.Color.foreground, 0.055)
    : "transparent"

  HoverHandler {
    id: hover
  }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(10)
    spacing: Style.space(10)

    Text {
      textFormat: Text.PlainText
      Layout.fillWidth: true
      Layout.minimumWidth: Style.space(120)
      text: root.pkg
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      font.capitalization: Font.MixedCase
      elide: Text.ElideMiddle
    }

    Text {
      textFormat: Text.PlainText
      text: root.fromVersion
      color: Util.alpha(Commons.Color.foreground, 0.48)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.capitalization: Font.MixedCase
    }

    Text {
      textFormat: Text.PlainText
      text: "→"
      color: Util.alpha(Commons.Color.foreground, 0.3)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.capitalization: Font.MixedCase
    }

    Text {
      textFormat: Text.PlainText
      text: root.toVersion
      color: Commons.Color.accent
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      font.capitalization: Font.MixedCase
    }

    Rectangle {
      visible: root.aur
      Layout.preferredWidth: aurLabel.implicitWidth + Style.space(10)
      Layout.preferredHeight: Style.space(18)
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.accent, 0.12)
      border.width: Math.max(1, Style.space(1))
      border.color: Util.alpha(Commons.Color.accent, 0.35)

      Text {
        id: aurLabel
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "AUR"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
}
