import QtQuick
import qs.Commons
import "Model.js" as Model

// One core's compact trace: a label and live percentage over a miniature
// version of the average spark line. Same colour bands and same age-derived
// scroll as the large trace, just without stems or threshold guides.
Item {
  id: root

  property string coreName: ""
  property var seriesData: null

  property int intervalMs: 1000
  property int slotCount: 61
  property int capacity: 64
  property real goodValue: 50
  property real fairValue: 80

  property bool animated: false
  property real nowMs: 0

  property string fontFamily: "monospace"
  property color textPrimary: "#cacccc"
  property color textMeta: "#5e6066"
  property color guideColor: "#5e6066"
  property color goodColor: "#6bd2f9"
  property color fairColor: "#7dffff"
  property color poorColor: "#948dca"

  readonly property var samples: seriesData && seriesData.samples ? seriesData.samples : []
  readonly property real lastValue: samples.length > 0 ? samples[samples.length - 1].v : -1
  readonly property real shownValue: {
    if (!seriesData) return -1
    if (!animated) return lastValue
    return Model.easedHead(seriesData.headFrom, seriesData.headTo, seriesData.headStartMs, nowMs, intervalMs)
  }
  // A continuous heat ramp rather than the three hard bands: green up to the
  // good threshold, blending through amber at the fair threshold and into red
  // at 100%. The eased `shownValue` moves every frame, so the trace and its
  // percentage glide through the ramp instead of snapping at a boundary.
  readonly property color tint: {
    var v = shownValue
    if (!(v >= 0)) return textMeta

    var good = Math.max(0, goodValue)
    var fair = Math.max(good + 0.001, fairValue)

    if (v <= good) return goodColor
    if (v <= fair) {
      var t = (v - good) / (fair - good)
      return mixColor(goodColor, fairColor, smooth(t))
    }
    var t2 = (v - fair) / Math.max(0.001, 100 - fair)
    return mixColor(fairColor, poorColor, smooth(Math.min(1, t2)))
  }

  function smooth(t) {
    var x = Math.max(0, Math.min(1, t))
    return x * x * (3 - 2 * x)
  }

  function mixColor(a, b, t) {
    return Qt.rgba(
      a.r + (b.r - a.r) * t,
      a.g + (b.g - a.g) * t,
      a.b + (b.b - a.b) * t,
      a.a + (b.a - a.a) * t)
  }

  readonly property int sparkHeight: Style.space(20)
  implicitHeight: labelRow.height + Style.spacing.xxs + sparkHeight

  Column {
    id: column
    width: parent.width
    spacing: Style.spacing.xxs

    Item {
      id: labelRow
      width: parent.width
      height: Style.font.bodySmall + 2

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        // Empty for core 0: a row of "C0..C11" reads as noise, while the
        // number alone plus the percentage is enough at this size.
        text: "C" + Model.coreLabel(root.coreName)
        textFormat: Text.PlainText
        color: root.textPrimary
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }

      Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: Model.fmtPct(root.shownValue)
        textFormat: Text.PlainText
        color: root.tint
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
      }
    }

    Sparkline {
      width: parent.width
      height: root.sparkHeight
      samples: root.samples
      intervalMs: root.intervalMs
      slotCount: root.slotCount
      capacity: root.capacity
      headValue: root.animated ? root.shownValue : -1
      nowMs: root.nowMs
      traceColor: root.tint
      guideColor: root.guideColor
      goodValue: root.goodValue
      fairValue: root.fairValue
      goodColor: root.goodColor
      fairColor: root.fairColor
      showGuides: false
      showStems: false
      lineWidth: 1.3
      dotRadius: 1.8
      haloRadius: 3.6
    }
  }
}
