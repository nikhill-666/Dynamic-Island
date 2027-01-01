import QtQuick
import qs.Commons
import "ConnectivityModel.js" as Model

// One compact latency row: identity on the left, a sliding spark line in the
// middle, the live reading on the right.
//
// This owns no poller and no history: Service.qml runs one script that pings
// every target in parallel, stores the samples and increments `revision`. The
// popup and the tiled window bind the same arrays into their own rows, so both
// surfaces show the same trace without a second poller.
//
// The trace is the same idea as nik.ping's larger rows: x comes from each
// sample's age, not its index, so the line glides right at a constant rate; the
// newest point eases into each reading across one interval instead of snapping;
// and the y-axis rescales to the visible window so sub-millisecond LAN noise is
// legible rather than a flat line on the floor.
Item {
  id: root

  // ---- identity ------------------------------------------------------------
  property string name: ""
  property string host: ""
  // Optional Nerd Font glyph shown before the name. Used for the internet row.
  property string glyph: ""

  // ---- thresholds ----------------------------------------------------------
  property real goodMs: 10
  property real fairMs: 30

  // Jitter is only shown where it earns the width: the internet row, where
  // latency varies enough to matter for calls/gaming.
  property bool showJitter: false

  // ---- sampling ------------------------------------------------------------
  property int intervalSec: 2
  property int spanSeconds: 120
  property bool animated: false
  // Height of the trace itself. Rows in the big MESH LATENCY card are taller
  // than the compact server rows, so they ask for a taller trace.
  property real sparkHeight: Style.space(30)

  // ---- optional CPU trace --------------------------------------------------
  // Only the three SSH-reachable servers carry one. The history and revision
  // come from Service.qml, exactly like the latency samples.
  property bool hasCpu: false
  property var cpuSamples: []
  property int cpuRevision: 0

  // ---- theme ---------------------------------------------------------------
  property string fontFamily: "monospace"
  property color textPrimary: "#cacccc"
  property color textMeta: "#5e6066"
  property color goodColor: "#6bd2f9"
  property color fairColor: "#7dffff"
  property color poorColor: "#948dca"
  property color downColor: "#e2564f"

  // ---- derived geometry ----------------------------------------------------
  readonly property int intervalMs: Math.max(250, Math.round(intervalSec * 1000))
  readonly property int slotCount: Math.max(2, Math.round(spanSeconds * 1000 / intervalMs) + 1)
  readonly property int capacity: slotCount + 3

  // The tiled window can be much narrower than the popup. Shrink the fixed
  // columns and let the network trace take what is left.
  readonly property bool compact: width < Style.space(430)
  readonly property int nameWidth: Style.space(compact ? 104 : 138)
  readonly property int readingWidth: Style.space(
    root.showJitter ? (compact ? 118 : 148) : (compact ? 66 : 88))
  readonly property int cpuSparkWidth: Style.space(compact ? 54 : 64)
  readonly property int cpuReadWidth: Style.space(compact ? 34 : 40)
  readonly property int cardGap: Style.spacing.sm
  readonly property int cardPad: Style.space(2)
  readonly property int cardInnerGap: Style.spacing.sm
  readonly property int cpuCardWidth: cpuSparkWidth + cpuReadWidth + cardInnerGap + 2 * cardPad
  readonly property int netCardWidth: Math.max(Style.space(70),
    width - nameWidth - (hasCpu ? cpuCardWidth + cardGap : 0) - cardGap)
  readonly property int netSparkWidth: Math.max(Style.space(20),
    netCardWidth - readingWidth - cardInnerGap - 2 * cardPad)

  readonly property real lastCpu: cpuSamples.length > 0 ? cpuSamples[cpuSamples.length - 1].v : -1
  readonly property color cpuColor: lastCpu >= 95 ? poorColor
    : (lastCpu >= 80 ? fairColor : goodColor)

  // ---- state ---------------------------------------------------------------
  // Bound in from the service; this row never assigns either of them.
  property var samples: []
  property int revision: 0
  // True once this surface has picked up the service history. Until then a
  // non-empty `samples` is history that arrived after the row was created, so
  // it should be adopted rather than eased in from zero.
  property bool adopted: false
  property real headFrom: 0
  property real headTo: 0
  property real headStartMs: 0
  property real headNow: -1
  property real axisNow: 0.5

  readonly property int durationMs: intervalMs
  readonly property real lastRtt: samples.length > 0 ? samples[samples.length - 1].v : -1
  // "unknown" rather than "down" before the first probe lands: an empty sample
  // set is a missing reading, not an outage, and must not flash the chip red on
  // every shell restart.
  readonly property string bandNow: samples.length === 0
    ? "unknown"
    : Model.band(lastRtt, goodMs, fairMs)
  readonly property bool down: bandNow === "down"
  readonly property color traceColor: bandNow === "down" ? downColor
    : bandNow === "unknown" ? textMeta
      : bandNow === "good" ? goodColor
        : bandNow === "fair" ? fairColor : poorColor
  readonly property var window: Model.stats(samples)

  // 20% headroom over the tallest point on screen, never below the floor.
  readonly property real axisTargetMs: {
    var peak = 0
    for (var i = 0; i < samples.length; i++) {
      var v = samples[i].v
      if (v > peak) peak = v
    }
    return Math.max(0.05, peak * 1.2)
  }

  implicitHeight: Style.space(38)

  // ---- animation -----------------------------------------------------------
  function easedHead(nowMs) {
    if (durationMs <= 0) return headTo
    var p = Math.max(0, Math.min(1, (nowMs - headStartMs) / durationMs))
    var e = p >= 1 ? 1 : 1 - Math.pow(1 - p, 3)
    return headFrom + (headTo - headFrom) * e
  }

  function syncHead() {
    headNow = easedHead(Date.now())
    var target = axisTargetMs
    if (animated) {
      // Rise fast so a spike is legible on arrival; fall slowly so ordinary
      // samples do not make the whole row breathe.
      axisNow += (target - axisNow) * (target > axisNow ? 0.34 : 0.03)
      if (Math.abs(target - axisNow) < target * 0.002) axisNow = target
    } else {
      axisNow = target
    }
    spark.requestPaint()
  }

  // A surface can be created after the service already has history (the window
  // opening for the first time, or a hot reload). Start at the newest sample
  // instead of easing in from zero.
  function adoptCurrent() {
    var last = samples.length > 0 ? samples[samples.length - 1].v : -1
    var v = last >= 0 ? last : 0
    headFrom = v
    headTo = v
    headStartMs = 0
    headNow = v
    adopted = true
    axisNow = Math.max(0.05, axisTargetMs)
    spark.requestPaint()
  }

  function reset() {
    // Never clear `samples`: they belong to the service and are bound in.
    adopted = false
    headFrom = 0
    headTo = 0
    headStartMs = 0
    headNow = -1
    axisNow = 0.5
    spark.requestPaint()
  }

  Component.onCompleted: if (root.samples.length > 0) root.adoptCurrent()

  onSamplesChanged: if (!root.adopted && root.samples.length > 0) root.adoptCurrent()

  // One new sample from the service. Ease the leading edge across one interval
  // while the surface is visible; otherwise snap so a closed panel costs no
  // drawing.
  onRevisionChanged: {
    if (root.samples.length === 0) {
      root.adopted = false
      root.headFrom = 0
      root.headTo = 0
      root.headStartMs = 0
      root.headNow = 0
      root.axisNow = 0.05
      spark.requestPaint()
      return
    }

    var last = root.samples[root.samples.length - 1].v
    root.headFrom = Math.max(0, root.headNow >= 0 ? root.headNow : root.headTo)
    root.headTo = last >= 0 ? last : 0
    root.headStartMs = Date.now()

    if (root.animated) root.syncHead()
    else {
      root.headNow = root.headTo
      root.axisNow = root.axisTargetMs
      spark.requestPaint()
    }
  }

  onHostChanged: reset()
  onIntervalSecChanged: reset()
  onSpanSecondsChanged: reset()
  // Snap the axis on the way open: chasing it would draw a quarter second of
  // clamped trace before it settled onto the peak actually on screen.
  onAnimatedChanged: {
    if (animated) {
      axisNow = axisTargetMs
      syncHead()
    }
  }

  Timer {
    interval: 33
    repeat: true
    running: root.animated
    onTriggered: root.syncHead()
  }

  // ---- content -------------------------------------------------------------
  Row {
    anchors.fill: parent
    spacing: root.cardGap

    // Name, host, health dot.
    Item {
      width: root.nameWidth
      height: parent.height

      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        spacing: Style.spacing.xxs

        Row {
          width: parent.width
          spacing: Style.space(5)

          Rectangle {
            width: Style.space(6)
            height: Style.space(6)
            radius: width / 2
            color: root.traceColor
            opacity: root.samples.length > 0 ? 1 : 0.35
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            visible: root.glyph.length > 0
            text: root.glyph
            textFormat: Text.PlainText
            color: root.down ? root.downColor : root.textPrimary
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            width: parent.width - Style.space(11) - (root.glyph.length > 0 ? Style.space(18) : 0)
            text: root.name.length > 0 ? root.name.toUpperCase() : root.host
            textFormat: Text.PlainText
            color: root.down ? root.downColor : root.textPrimary
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            font.letterSpacing: 0.5
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Text {
          width: parent.width
          text: root.host
          textFormat: Text.PlainText
          color: root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    // Network section: the trace and its readout share a card tinted by the
    // current band, so the network half is visually distinct from the CPU half.
    Rectangle {
      width: root.netCardWidth
      height: parent.height
      radius: Style.space(4)
      color: Util.alpha(root.traceColor, 0.035)
      border.width: 1
      border.color: Util.alpha(root.traceColor, 0.30)

      Row {
        anchors.fill: parent
        anchors.margins: Style.space(root.cardPad)
        spacing: root.cardInnerGap

        // Network spark line.
        Item {
          width: root.netSparkWidth
          height: parent.height

      Canvas {
        id: spark
        width: parent.width
        height: root.sparkHeight
        anchors.verticalCenter: parent.verticalCenter

        onPaint: {
          var ctx = getContext("2d")
          if (!ctx) return
          var w = width, h = height
          ctx.clearRect(0, 0, w, h)
          if (w < 8 || h < 6) return

          var pad = 2
          var axis = root.axisNow > 0 ? root.axisNow : 0.05
          var s = root.samples
          var n = s.length

          ctx.strokeStyle = Util.alpha(root.textMeta, 0.25)
          ctx.lineWidth = 1
          ctx.beginPath()
          ctx.moveTo(0, h - pad + 0.5)
          ctx.lineTo(w, h - pad + 0.5)
          ctx.stroke()

          if (n === 0) return

          var slot = (w - 2 * pad) / (root.slotCount - 1)
          var now = Date.now()
          var pts = []
          var count = Math.min(n, root.capacity)
          for (var i = 0; i < count; i++) {
            var sm = s[n - 1 - i]
            var age = (now - sm.t) / root.intervalMs
            if (age < 0) age = 0
            var x = pad + age * slot
            if (x > w - pad + slot) break
            var v = i === 0 ? (root.headNow >= 0 ? root.headNow : 0) : (sm.v >= 0 ? sm.v : 0)
            if (v > axis) v = axis
            if (!(v > 0)) v = 0
            pts.push({ x: x, y: pad + (h - 2 * pad) * (1 - v / axis), lost: sm.v < 0 })
          }
          if (pts.length === 0) return

          var col = root.traceColor

          var fill = ctx.createLinearGradient(0, pad, 0, h - pad)
          fill.addColorStop(0, Util.alpha(col, 0.28))
          fill.addColorStop(1, Util.alpha(col, 0.02))
          ctx.fillStyle = fill
          ctx.beginPath()
          ctx.moveTo(pts[0].x, h - pad)
          for (var f = 0; f < pts.length; f++) ctx.lineTo(pts[f].x, pts[f].y)
          ctx.lineTo(pts[pts.length - 1].x, h - pad)
          ctx.closePath()
          ctx.fill()

          if (pts.length >= 2) {
            function segment(p0, p1, p2, p3) {
              ctx.bezierCurveTo(
                p1.x + (p2.x - p0.x) / 6, p1.y + (p2.y - p0.y) / 6,
                p2.x - (p3.x - p1.x) / 6, p2.y - (p3.y - p1.y) / 6,
                p2.x, p2.y)
            }
            ctx.strokeStyle = col
            ctx.lineWidth = 1.5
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

          ctx.fillStyle = root.downColor
          for (var q = 1; q < pts.length; q++) {
            if (!pts[q].lost) continue
            ctx.fillRect(pts[q].x - 1, h - pad - 2, 2, 3)
          }

          var head = pts[0]
          ctx.fillStyle = Util.alpha(col, 0.22)
          ctx.beginPath()
          ctx.arc(head.x, head.y, 3.8, 0, Math.PI * 2)
          ctx.fill()
          ctx.fillStyle = col
          ctx.beginPath()
          ctx.arc(head.x, head.y, 1.8, 0, Math.PI * 2)
          ctx.fill()
        }
      }
    }

    // Live network reading.
    Text {
      width: root.readingWidth
      height: parent.height
      verticalAlignment: Text.AlignVCenter
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: {
        if (root.down) return "DOWN"
        var v = root.animated && root.headNow >= 0 ? root.headNow : root.lastRtt
        var s = Model.fmtMs(v) + " ms"
        if (root.window.lossPct > 0) s += " · " + root.window.lossPct + "%"
        if (root.showJitter && root.window.jitterMs >= 0)
          s += " · jit " + Model.fmtMs(root.window.jitterMs)
        return s
      }
      color: root.traceColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      elide: Text.ElideRight
    }
      }
    }

    // CPU section: its own card, tinted by the CPU band so a hot server reads
    // as a separate signal rather than another network number.
    Rectangle {
      visible: root.hasCpu
      width: root.cpuCardWidth
      height: parent.height
      radius: Style.space(4)
      color: Util.alpha(root.cpuColor, 0.035)
      border.width: 1
      border.color: Util.alpha(root.cpuColor, 0.30)

      Row {
        anchors.fill: parent
        anchors.margins: Style.space(root.cardPad)
        spacing: root.cardInnerGap

        // CPU trace (Solaris / Arrstack / Artemis only).
        Item {
          visible: root.hasCpu
          width: Style.space(root.cpuSparkWidth)
          height: parent.height

      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        spacing: 1

        Text {
          textFormat: Text.PlainText
          text: "CPU"
          color: root.textMeta
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.letterSpacing: 0.5
        }

        CpuSpark {
          width: parent.width
          height: Style.space(22)
          samples: root.cpuSamples
          revision: root.cpuRevision
          intervalSec: root.intervalSec
          spanSeconds: root.spanSeconds
          animated: root.animated
          lineColor: root.cpuColor
          textMeta: root.textMeta
        }
      }
    }

    Text {
      visible: root.hasCpu
      width: Style.space(root.cpuReadWidth)
      height: parent.height
      verticalAlignment: Text.AlignVCenter
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: Model.fmtPct(root.lastCpu)
      color: root.lastCpu >= 0 ? root.cpuColor : root.textMeta
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }
      }
    }
  }
}
