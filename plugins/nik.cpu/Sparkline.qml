import QtQuick
import qs.Commons

// A continuously-scrolling spark line, shared by the average trace and every
// per-core tile.
//
// Position comes from sample age rather than sample index: every point slides
// rightward by one slot per interval and falls off the right edge, so the trace
// flows instead of stepping once a second. The newest point is drawn at
// `headValue`, which the owner eases across the interval between samples.
//
// Unlike the ping traces this axis is fixed at 0-100%. CPU cores are only
// comparable to each other on the same scale, and a rescaled axis would make
// an idle core look as busy as a pinned one. The threshold guides therefore
// never leave the canvas.
Canvas {
  id: root

  // ---- data ---------------------------------------------------------------
  property var samples: []
  property int intervalMs: 1000
  property int slotCount: 61
  property int capacity: 64
  property real headValue: -1
  property real nowMs: 0

  // ---- axis ---------------------------------------------------------------
  property real axisMax: 100
  property real goodValue: 50
  property real fairValue: 80

  // ---- theme --------------------------------------------------------------
  property color traceColor: "#6bd2f9"
  property color guideColor: "#5e6066"
  property color goodColor: "#6bd2f9"
  property color fairColor: "#7dffff"

  // ---- drawing ------------------------------------------------------------
  property bool showGuides: true
  property bool showStems: true
  property real lineWidth: 1.6
  property real dotRadius: 2.3
  property real haloRadius: 5.5

  onSamplesChanged: requestPaint()
  onHeadValueChanged: requestPaint()
  onNowMsChanged: requestPaint()
  onIntervalMsChanged: requestPaint()
  onSlotCountChanged: requestPaint()
  onCapacityChanged: requestPaint()
  onAxisMaxChanged: requestPaint()
  onTraceColorChanged: requestPaint()
  onGuideColorChanged: requestPaint()
  onGoodValueChanged: requestPaint()
  onFairValueChanged: requestPaint()
  onShowGuidesChanged: requestPaint()
  onShowStemsChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  onPaint: {
    var ctx = getContext("2d")
    if (!ctx) return

    var w = width
    var h = height
    ctx.clearRect(0, 0, w, h)
    if (w < 8 || h < 8) return

    var pad = 3
    var axis = root.axisMax > 0 ? root.axisMax : 100

    // Baseline
    ctx.strokeStyle = Util.alpha(root.guideColor, 0.2)
    ctx.lineWidth = 1
    ctx.beginPath()
    ctx.moveTo(0, h - pad + 0.5)
    ctx.lineTo(w, h - pad + 0.5)
    ctx.stroke()

    // Threshold guides. Always on-scale here, so they are always drawn when
    // the tile has enough height to carry them without turning into noise.
    if (root.showGuides) {
      var guides = [
        { value: root.fairValue, color: root.fairColor },
        { value: root.goodValue, color: root.goodColor }
      ]
      for (var j = 0; j < guides.length; j++) {
        var t = guides[j].value
        if (!(t > 0) || t >= axis) continue
        var ty = pad + (h - 2 * pad) * (1 - t / axis)
        ctx.strokeStyle = Util.alpha(guides[j].color, 0.3)
        ctx.lineWidth = 1
        ctx.setLineDash([2, 4])
        ctx.beginPath()
        ctx.moveTo(0, ty + 0.5)
        ctx.lineTo(w, ty + 0.5)
        ctx.stroke()
        ctx.setLineDash([])
      }
    }

    var s = root.samples
    var n = s ? s.length : 0
    if (n === 0) return

    // Points, newest first. x is age-derived so the trace glides rightward.
    var slot = (w - 2 * pad) / Math.max(1, root.slotCount - 1)
    var now = root.nowMs > 0 ? root.nowMs : Date.now()
    var pts = []
    var count = Math.min(n, root.capacity)
    for (var i = 0; i < count; i++) {
      var sample = s[n - 1 - i]
      var age = (now - sample.t) / root.intervalMs
      if (age < 0) age = 0
      var x = pad + age * slot
      if (x > w - pad + slot) break

      var v = i === 0 && root.headValue >= 0
        ? root.headValue
        : (sample.v >= 0 ? sample.v : 0)
      if (v > axis) v = axis
      if (!(v > 0)) v = 0
      pts.push({ x: x, y: pad + (h - 2 * pad) * (1 - v / axis) })
    }
    if (pts.length === 0) return

    var col = root.traceColor

    // Stems from the baseline up to each reading. The main trace keeps them
    // (they are how a single spike reads as a spike); the tiny core tiles turn
    // them off because at 20px high they merge into a solid block.
    if (root.showStems) {
      ctx.strokeStyle = Util.alpha(col, 0.28)
      ctx.lineWidth = Math.max(1, Math.min(3, slot - 1))
      ctx.lineCap = "butt"
      for (var k = 0; k < pts.length; k++) {
        ctx.beginPath()
        ctx.moveTo(pts[k].x, h - pad)
        ctx.lineTo(pts[k].x, pts[k].y)
        ctx.stroke()
      }
    }

    // Smooth curve through the tops (Catmull-Rom as cubic beziers).
    if (pts.length >= 2) {
      function segment(p0, p1, p2, p3) {
        ctx.bezierCurveTo(
          p1.x + (p2.x - p0.x) / 6, p1.y + (p2.y - p0.y) / 6,
          p2.x - (p3.x - p1.x) / 6, p2.y - (p3.y - p1.y) / 6,
          p2.x, p2.y)
      }
      ctx.strokeStyle = col
      ctx.lineWidth = root.lineWidth
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.beginPath()
      ctx.moveTo(pts[0].x, pts[0].y)
      for (var m = 1; m < pts.length; m++) {
        segment(m === 1 ? pts[0] : pts[m - 2], pts[m - 1], pts[m],
          m + 1 < pts.length ? pts[m + 1] : pts[m])
      }
      ctx.stroke()
    }

    // Live edge: the newest sample, with a soft halo.
    var head = pts[0]
    if (root.haloRadius > 0) {
      ctx.fillStyle = Util.alpha(col, 0.22)
      ctx.beginPath()
      ctx.arc(head.x, head.y, root.haloRadius, 0, Math.PI * 2)
      ctx.fill()
    }
    if (root.dotRadius > 0) {
      ctx.fillStyle = col
      ctx.beginPath()
      ctx.arc(head.x, head.y, root.dotRadius, 0, Math.PI * 2)
      ctx.fill()
    }
  }
}
