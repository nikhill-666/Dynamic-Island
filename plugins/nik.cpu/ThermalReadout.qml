import QtQuick
import qs.Commons

// One temperature row: a small-caps label on the left, the live degrees on
// the right. Designed to stack in the narrow column beside the fans.
Item {
  id: root

  property string label: ""
  property real celsius: -1
  property real goodC: 70
  property real fairC: 85

  property string fontFamily: "monospace"
  property color textPrimary: "#cacccc"
  property color textMeta: "#5e6066"
  property color goodColor: "#6bd2f9"
  property color fairColor: "#7dffff"
  property color poorColor: "#948dca"

  readonly property string band: celsius < 0 ? "unknown"
    : celsius < goodC ? "good"
      : celsius < fairC ? "fair" : "poor"
  readonly property color tint: band === "poor" ? poorColor
    : band === "fair" ? fairColor
      : band === "unknown" ? textMeta : goodColor

  implicitWidth: labelText.implicitWidth + Style.spacing.sm + valueText.implicitWidth
  implicitHeight: Math.max(labelText.implicitHeight, valueText.implicitHeight)

  Text {
    id: labelText
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    text: root.label
    textFormat: Text.PlainText
    color: root.textMeta
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.letterSpacing: 1
  }

  Text {
    id: valueText
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    text: root.celsius >= 0 ? Math.round(root.celsius) + "°C" : "—"
    textFormat: Text.PlainText
    color: root.tint
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    font.bold: true
  }
}
