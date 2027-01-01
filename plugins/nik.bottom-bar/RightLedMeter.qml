import QtQuick

// Segmented LED cell meter (lit cells + glow + peak hold), used by the right
// sidebar upload/download panel. Value is 0..100.
Item {
  id: root

  property real value: 0
  property real peakValue: 0
  property color goodColor: "#6bd2f9"
  property color fairColor: "#7dffff"
  property color poorColor: "#948dca"
  property color textPrimary: "#cacccc"
  property color textMeta: "#5e6066"

  readonly property real frac: Math.max(0, Math.min(1, (value >= 0 ? value : 0) / 100))
  readonly property real peakFrac: Math.max(0, Math.min(1, (peakValue >= 0 ? peakValue : 0) / 100))

  Rectangle {
    anchors.fill: parent
    radius: 4
    color: Qt.rgba(0, 0, 0, 0.22)
    border.width: 1
    border.color: Qt.rgba(root.textPrimary.r, root.textPrimary.g, root.textPrimary.b, 0.08)
  }

  Item {
    id: bar
    x: 4
    y: 4
    width: parent.width - 8
    height: parent.height - 8

    readonly property int gap: 2
    readonly property int count: Math.max(4, Math.min(28, Math.floor((width + gap) / (7 + gap))))
    readonly property real cellW: Math.max(1, (width - gap * (count - 1)) / count)

    function zoneColor(index) {
      var f = (index + 0.5) / count * 100
      if (f > 84) return root.poorColor
      if (f > 62) return root.fairColor
      return root.goodColor
    }

    Repeater {
      model: bar.count
      delegate: Item {
        x: index * (bar.cellW + bar.gap)
        y: 0
        width: bar.cellW
        height: bar.height

        readonly property real level: Math.max(0, Math.min(1, root.frac * bar.count - index))
        readonly property color cellColor: bar.zoneColor(index)

        Rectangle {
          anchors.centerIn: parent
          width: parent.width + 4
          height: parent.height + 4
          radius: 4
          color: parent.cellColor
          opacity: parent.level * 0.14
        }
        Rectangle {
          anchors.fill: parent
          radius: 1.5
          color: Qt.rgba(root.textMeta.r, root.textMeta.g, root.textMeta.b, 0.20)
          border.width: 1
          border.color: Qt.rgba(root.textPrimary.r, root.textPrimary.g, root.textPrimary.b, 0.07)
        }
        Rectangle {
          anchors.fill: parent
          radius: 1.5
          color: parent.cellColor
          opacity: parent.level
        }
      }
    }

    Rectangle {
      visible: root.peakFrac > 0.005
      x: Math.max(0, Math.min(bar.width - width, root.peakFrac * bar.width - width / 2))
      y: -2
      width: 2
      height: bar.height + 4
      radius: 1
      color: Qt.rgba(root.textPrimary.r, root.textPrimary.g, root.textPrimary.b, 0.85)
      opacity: 0.8
    }
  }
}
