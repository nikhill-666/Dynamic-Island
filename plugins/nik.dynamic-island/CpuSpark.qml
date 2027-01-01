import QtQuick
import qs.Commons
import "ConnectivityModel.js" as Model

// A compact CPU trace for the three servers: a single line on a fixed 0-100%
// axis, with gaps for lost SSH reads. The service owns the history; this only
// eases the newest point and paints, exactly like the latency row beside it.
Item {
  id: root

  property var samples: []
  property int revision: 0
  property int intervalSec: 2
  property int spanSeconds: 120
  property bool animated: false
  property color lineColor: "#6bd2f9"
  property color textMeta: "#5e6066"

  readonly property int intervalMs: Math.max(250, Math.round(intervalSec * 1000))
  readonly property int slotCount: Math.max(2, Math.round(spanSeconds * 1000 / intervalMs) + 1)
  readonly property int capacity: slotCount + 3

  property bool adopted: false
  property real headFrom: 0
  property real headTo: 0
  property real headStartMs: 0
  property real headNow: -1

  readonly property real lastPct: samples.length > 0 ? samples[samples.length - 1].v : -1

  implicitHeight: Style.space(22)

  function easedHead(nowMs) {
    if (intervalMs <= 0) return headTo
    var p = Math.max(0, Math.min(1, (nowMs - headStartMs) / intervalMs))
    var e = p >= 1 ? 1 : 1 - Math.pow(1 - p, 3)
    return headFrom + (headTo - headFrom) * e
  }

  function syncHead() {
    headNow = easedHead(Date.now())
    spark.requestPaint()
  }

  function adoptCurrent() {
    var v = lastPct >= 0 ? lastPct : 0
    headFrom = v
    headTo = v
    headStartMs = 0
    headNow = v
    adopted = true
    spark.requestPaint()
  }

  function reset() {
    adopted = false
    headFrom = 0
    headTo = 0
    headStartMs = 0
    headNow = -1
    spark.requestPaint()
  }

  Component.onCompleted: if (samples.length > 0) adoptCurrent()
  onSamplesChanged: if (!adopted && samples.length > 0) adoptCurrent()
  onRevisionChanged: {
    if (samples.length === 0) {
      adopted = false
      headNow = 0
      headFrom = 0
      headTo = 0
      headStartMs = 0
      spark.requestPaint()
      return
    }

    var last = samples[samples.length - 1].v
    headFrom = Math.max(0, headNow >= 0 ? headNow : headTo)
    headTo = last >= 0 ? last : 0
    headStartMs = Date.now()
    if (animated) syncHead()
    else {
      headNow = headTo
      spark.requestPaint()
    }
  }
  onIntervalSecChanged: reset()
  onSpanSecondsChanged: reset()
  onAnimatedChanged: if (animated) syncHead()

  Timer {
    interval: 33
    repeat: true
    running: root.animated
    onTriggered: root.syncHead()
  }

  Canvas {
    id: spark
    anchors.fill: parent

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      var w = width, h = height
      ctx.clearRect(0, 0, w, h)
      if (w < 6 || h < 4) return

      var pad = 1
      var floor = h - pad

      ctx.strokeStyle = Util.alpha(root.textMeta, 0.2)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(0, floor + 0.5)
      ctx.lineTo(w, floor + 0.5)
      ctx.stroke()

      if (root.samples.length === 0) return

      var slot = (w - 2 * pad) / (root.slotCount - 1)
      var now = Date.now()
      var pts = []
      var n = root.samples.length
      var count = Math.min(n, root.capacity)

      for (var i = 0; i < count; i++) {
        var sm = root.samples[n - 1 - i]
        var age = (now - sm.t) / root.intervalMs
        if (age < 0) age = 0
        var x = pad + age * slot
        if (x > w - pad + slot) break
        var valid = sm.v >= 0
        var v = i === 0 ? (root.headNow >= 0 ? root.headNow : 0) : (valid ? sm.v : 0)
        if (v > 100) v = 100
        if (!(v > 0)) v = 0
        pts.push({
          x: x,
          y: pad + (h - 2 * pad) * (1 - v / 100),
          valid: valid
        })
      }
      if (pts.length === 0) return

      // Draw from oldest to newest, lifting the pen at a lost read so a failed
      // SSH poll is a gap rather than a dip to zero.
      ctx.strokeStyle = root.lineColor
      ctx.lineWidth = 1.3
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.beginPath()
      var started = false
      for (var k = pts.length - 1; k >= 0; k--) {
        var p = pts[k]
        if (!p.valid) {
          started = false
          continue
        }
        if (!started) {
          ctx.moveTo(p.x, p.y)
          started = true
        } else {
          ctx.lineTo(p.x, p.y)
        }
      }
      ctx.stroke()

      if (pts[0].valid) {
        ctx.fillStyle = Util.alpha(root.lineColor, 0.2)
        ctx.beginPath()
        ctx.arc(pts[0].x, pts[0].y, 2.8, 0, Math.PI * 2)
        ctx.fill()
        ctx.fillStyle = root.lineColor
        ctx.beginPath()
        ctx.arc(pts[0].x, pts[0].y, 1.4, 0, Math.PI * 2)
        ctx.fill()
      }
    }
  }
}
