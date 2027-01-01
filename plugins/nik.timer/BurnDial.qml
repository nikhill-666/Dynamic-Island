import QtQuick
import qs.Commons
import qs.Commons as Commons

// An ember burning along an inward spiral: the fuse starts as a full glowing
// coil at the rim, and as time falls the bright ember eats it from the outside
// in, shedding sparks until it reaches the centre and bursts.
//
// Progress is the remaining fraction (1 at start, 0 at expiry). The ghost
// coil keeps the shape legible as the live fuse shortens.
Item {
  id: root

  property real progress: 1
  property bool running: false
  property bool paused: false
  property bool finished: false
  property real clock: 0
  property real burstClock: 0
  property string timeText: "00:00"
  property string captionText: ""
  property color accentColor: Commons.Color.accent
  property color urgentColor: Commons.Color.urgent
  property color textColor: Commons.Color.popups.text

  readonly property int turnSamples: 280
  readonly property real turns: 2.25
  readonly property int timeSize: {
    var len = root.timeText.length
    var scale = len >= 8 ? 0.62 : (len === 7 ? 0.72 : (len === 6 ? 0.84 : 1.0))
    return Math.max(22, Math.round(Math.min(Style.font.displayLarge * 1.7,
      root.width * 0.158) * scale))
  }

  onProgressChanged: canvas.requestPaint()
  onRunningChanged: canvas.requestPaint()
  onPausedChanged: canvas.requestPaint()
  onFinishedChanged: canvas.requestPaint()
  onClockChanged: canvas.requestPaint()
  onBurstClockChanged: canvas.requestPaint()
  onAccentColorChanged: canvas.requestPaint()
  onUrgentColorChanged: canvas.requestPaint()
  onTextColorChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      var w = width
      var h = height
      ctx.clearRect(0, 0, w, h)
      if (w < 40 || h < 40) return

      var cx = w / 2
      var cy = h / 2
      // Leave room for the ember's glow and upward sparks so the coil never
      // touches the Canvas edge (which would clip the glow to a flat line).
      var outer = Math.min(w, h) / 2 - Math.max(12, w * 0.095)
      var inner = outer * 0.66
      var turns = root.turns

      function pointAt(t) {
        var a = -Math.PI / 2 + t * turns * Math.PI * 2
        var r = outer + (inner - outer) * t
        return { x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r, a: a, r: r }
      }

      function traceSpiral(fromT, toT) {
        var steps = Math.max(2, Math.ceil(root.turnSamples * Math.abs(toT - fromT)))
        var p0 = pointAt(fromT)
        ctx.beginPath()
        ctx.moveTo(p0.x, p0.y)
        for (var i = 1; i <= steps; i++) {
          var p = pointAt(fromT + (toT - fromT) * i / steps)
          ctx.lineTo(p.x, p.y)
        }
      }

      var progress = Util.clamp(root.progress, 0, 1)
      var finished = root.finished
      var paused = root.paused
      var headT = 1 - progress
      var now = root.clock
      var hot = finished
        ? root.urgentColor
        : Util.mix(root.accentColor, root.urgentColor,
            Util.clamp((0.15 - progress) / 0.15, 0, 1))
      var pulseSpeed = progress < 0.12 ? 90 : 150
      var pulse = root.running ? (0.5 + 0.5 * Math.sin(now / pulseSpeed)) : 0.35

      // Soft colour wash behind the digits.
      var wash = ctx.createRadialGradient(cx, cy, 0, cx, cy, inner * 1.3)
      if (finished) {
        var burstPhase = (root.burstClock % 1600) / 1600
        wash.addColorStop(0, Util.alpha(root.urgentColor, 0.24 * (1 - burstPhase * 0.5)))
        wash.addColorStop(0.55, Util.alpha(root.urgentColor, 0.08))
      } else {
        wash.addColorStop(0, Util.alpha(hot, 0.10 + (root.running ? 0.05 * pulse : 0)))
        wash.addColorStop(0.55, Util.alpha(hot, 0.04))
      }
      wash.addColorStop(1, Util.alpha(hot, 0))
      ctx.fillStyle = wash
      ctx.beginPath()
      ctx.arc(cx, cy, inner * 1.3, 0, Math.PI * 2)
      ctx.fill()

      // Faint rim hairline and the whole ghost coil.
      ctx.strokeStyle = Util.alpha(root.textColor, 0.07)
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.arc(cx, cy, outer, 0, Math.PI * 2)
      ctx.stroke()

      traceSpiral(0, 1)
      ctx.strokeStyle = Util.alpha(root.textColor, 0.08)
      ctx.lineWidth = Math.max(1.2, outer * 0.009)
      ctx.lineCap = "round"
      ctx.lineJoin = "round"
      ctx.stroke()

      if (finished) {
        // Ring burst: waves leaving the centre.
        var ringCount = 3
        for (var ring = 0; ring < ringCount; ring++) {
          var phase = ((root.burstClock / 1600) + ring / ringCount) % 1
          var rr = inner * 0.18 + phase * (outer - inner * 0.18)
          ctx.strokeStyle = Util.alpha(root.urgentColor, 0.58 * (1 - phase))
          ctx.lineWidth = Math.max(1, outer * 0.015 * (1 - phase * 0.55))
          ctx.beginPath()
          ctx.arc(cx, cy, rr, 0, Math.PI * 2)
          ctx.stroke()
        }

        // Embers thrown out from the centre.
        if (!Style.reduceMotion) {
          var emberCount = 18
          for (var e = 0; e < emberCount; e++) {
            var emberPhase = ((root.burstClock / 1250) + e / emberCount) % 1
            var emberAngle = e * 2.399 + (e % 3) * 0.4
            var emberR = inner * 0.12 + emberPhase * outer * 0.95
            var ex = cx + Math.cos(emberAngle) * emberR
            var ey = cy + Math.sin(emberAngle) * emberR
            ctx.fillStyle = Util.alpha(Util.mix(root.urgentColor, "#ffffff", 0.4),
              0.75 * (1 - emberPhase))
            ctx.beginPath()
            ctx.arc(ex, ey, Math.max(0.9, outer * 0.012 * (1 - emberPhase * 0.5)), 0, Math.PI * 2)
            ctx.fill()
          }
        }

        // Central ember orb.
        var orbPulse = 0.5 + 0.5 * Math.sin(root.burstClock / 140)
        var orbR = outer * (0.055 + 0.012 * orbPulse)
        var orb = ctx.createRadialGradient(cx, cy, 0, cx, cy, orbR * 3.2)
        orb.addColorStop(0, Util.alpha(Util.mix(root.urgentColor, "#ffffff", 0.55), 0.9))
        orb.addColorStop(0.35, Util.alpha(root.urgentColor, 0.55))
        orb.addColorStop(1, Util.alpha(root.urgentColor, 0))
        ctx.fillStyle = orb
        ctx.beginPath()
        ctx.arc(cx, cy, orbR * 3.2, 0, Math.PI * 2)
        ctx.fill()

        // Short rays thrown in the gaps between the ghost coil.
        var rayCount = 16
        for (var q = 0; q < rayCount; q++) {
          var run = ((root.burstClock / 1600) + q / rayCount) % 1
          var a = q * Math.PI * 2 / rayCount + run * 0.3
          var r0 = inner * (0.75 + 0.1 * run)
          var r1 = r0 + (outer - inner) * (0.25 + 0.4 * run)
          ctx.strokeStyle = Util.alpha(root.urgentColor, 0.35 * (1 - run))
          ctx.lineWidth = Math.max(1, outer * 0.008)
          ctx.beginPath()
          ctx.moveTo(cx + Math.cos(a) * r0, cy + Math.sin(a) * r0)
          ctx.lineTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1)
          ctx.stroke()
        }
      } else {
        // Ash trail where the fuse has already burned.
        if (headT > 0.001) {
          traceSpiral(0, headT)
          ctx.strokeStyle = Util.alpha(root.textColor, 0.14)
          ctx.lineWidth = Math.max(1.2, outer * 0.010)
          ctx.stroke()

          var coolFrom = Math.max(0, headT - 0.06)
          if (headT - coolFrom > 0.002) {
            traceSpiral(coolFrom, headT)
            ctx.strokeStyle = Util.alpha(root.urgentColor, 0.35)
            ctx.lineWidth = Math.max(1.4, outer * 0.014)
            ctx.stroke()
          }
        }

        // Live fuse from the ember to the inner end.
        if (progress > 0.0005) {
          var hp = pointAt(headT)
          var tp = pointAt(1)
          var grad = ctx.createLinearGradient(hp.x, hp.y, tp.x, tp.y)
          grad.addColorStop(0, Util.alpha(Util.mix(hot, "#ffffff", 0.25), paused ? 0.55 : 0.95))
          grad.addColorStop(0.5, Util.alpha(hot, paused ? 0.45 : 0.72))
          grad.addColorStop(1, Util.alpha(root.accentColor, 0.34))

          traceSpiral(headT, 1)
          ctx.strokeStyle = Util.alpha(hot, paused ? 0.08 : 0.16)
          ctx.lineWidth = Math.max(3, outer * 0.075)
          ctx.lineCap = "round"
          ctx.lineJoin = "round"
          ctx.stroke()

          traceSpiral(headT, 1)
          ctx.strokeStyle = grad
          ctx.lineWidth = Math.max(2.2, outer * 0.028)
          ctx.stroke()
        }

        // Sparks peel off the ember and drift up and out.
        if (root.running && !paused && !Style.reduceMotion) {
          var sparkCount = 14
          for (var s = 0; s < sparkCount; s++) {
            var sparkPhase = ((now / 1100) + s / sparkCount) % 1
            var life = 1 - sparkPhase
            var emitT = Math.max(0, headT - 0.004 - 0.018 * ((s % 5) / 5))
            var ep = pointAt(emitT)
            var drift = outer * (0.03 + 0.12 * sparkPhase)
            var swirl = Math.sin(now / 260 + s * 1.9) * outer * 0.022 * sparkPhase
            var x = ep.x + Math.cos(ep.a) * drift * 0.85
              + Math.cos(ep.a + Math.PI / 2) * swirl
            var y = ep.y + Math.sin(ep.a) * drift * 0.55 - outer * 0.09 * sparkPhase
            var sr = Math.max(0.8, outer * (0.011 + (s % 3) * 0.003) * (1 - sparkPhase * 0.65))
            ctx.fillStyle = Util.alpha(s % 4 === 0 ? "#ffffff" : root.accentColor, 0.72 * life)
            ctx.beginPath()
            ctx.arc(x, y, sr, 0, Math.PI * 2)
            ctx.fill()
          }
        }

        // The ember head itself.
        if (progress > 0.0005) {
          var head = pointAt(headT)
          var scale = root.running ? 1 + 0.16 * pulse : 1
          var glowR = outer * 0.15 * scale
          var eg = ctx.createRadialGradient(head.x, head.y, 0, head.x, head.y, glowR)
          eg.addColorStop(0, Util.alpha(Util.mix(hot, "#ffffff", 0.65), paused ? 0.65 : 0.95))
          eg.addColorStop(0.3, Util.alpha(hot, paused ? 0.42 : 0.65))
          eg.addColorStop(1, Util.alpha(hot, 0))
          ctx.fillStyle = eg
          ctx.beginPath()
          ctx.arc(head.x, head.y, glowR, 0, Math.PI * 2)
          ctx.fill()

          ctx.fillStyle = Util.alpha(Util.mix(hot, "#ffffff", 0.72), paused ? 0.78 : 0.98)
          ctx.beginPath()
          ctx.arc(head.x, head.y, Math.max(2.2, outer * 0.023) * scale, 0, Math.PI * 2)
          ctx.fill()
        }
      }
    }
  }

  Column {
    anchors.centerIn: parent
    spacing: Math.max(1, Math.round(root.height * 0.004))

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: root.timeText
      color: root.finished ? root.urgentColor : root.textColor
      font.family: Style.font.family
      font.pixelSize: root.timeSize
      font.bold: true
      font.letterSpacing: -0.5
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      visible: root.captionText !== ""
      text: root.captionText
      color: root.finished
        ? Util.alpha(root.urgentColor, 0.9)
        : (root.paused ? Util.alpha(root.textColor, 0.75) : Util.alpha(root.textColor, 0.5))
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 1.4
    }
  }
}
