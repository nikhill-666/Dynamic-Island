import QtQuick
import qs.Commons
import qs.Commons as Commons

// Standard media chip shown in the expanded pill, both when idle and while
// media is playing. The mini cava beside the clock is visual only; clicking
// this chip opens the inline media panel.
Item {
  id: root

  property var controller: null
  property string fontFamily: Style.font.family
  property bool hovered: false
  property bool active: false
  property string widgetId: "omarchy.media"

  readonly property bool hasTrack: controller ? controller.hasMedia : false
  readonly property string glyph: hasTrack ? "󰐊" : "󰝚"
  readonly property string label: {
    if (!controller) return "MEDIA"
    if (!hasTrack) return "MEDIA"
    var t = String(controller.title || "").trim()
    var a = String(controller.artist || "").trim()
    if (t !== "" && a !== "") return t + "  ·  " + a
    return t !== "" ? t : a
  }

  readonly property real maxLabelWidth: 190
  readonly property real contentWidth: chipRow.implicitWidth
  readonly property color mutedInk: Util.alpha(Commons.Color.popups.text, 0.55)

  implicitWidth: Math.max(36, contentWidth + 16)
  implicitHeight: 34
  width: implicitWidth
  height: 34

  Behavior on width {
    NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
  }

  Rectangle {
    anchors.fill: parent
    radius: 10
    color: root.active
      ? Util.alpha(Commons.Color.accent, 0.20)
      : (root.hovered ? Util.alpha(Commons.Color.popups.text, 0.10) : "transparent")
    border.width: root.active ? 1 : 0
    border.color: Util.alpha(Commons.Color.accent, 0.55)
    Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
  }

  Row {
    id: chipRow
    anchors.centerIn: parent
    spacing: 6

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.glyph
      color: root.mutedInk
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      width: Math.min(root.maxLabelWidth, implicitWidth)
      text: root.label
      color: root.mutedInk
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
  }
}
